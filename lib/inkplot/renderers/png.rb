# frozen_string_literal: true

module Inkplot
  module Renderers
    module PNG
      # ponytail: 2x supersampling limits edge coverage accuracy; raise this or add exact area integration if visual tests show artifacts.
      ANTIALIAS = 2
      TILE = 16

      module_function

      def render(scene, scale: 1)
        scale = Float(scale)
        raise ArgumentError, "scale must be a positive integer" unless scale.positive? && scale.finite? && scale == scale.to_i

        require_dependencies
        scale = scale.to_i
        factor = scale * ANTIALIAS
        image = Tessel::Image.new(scene.width * factor, scene.height * factor)
        warn_of_missing_characters(scene)
        fonts = {}
        scene.elements.each { |element| draw(image, element, factor, fonts:) }

        seen = {}
        clip = scene.clip.map { |coordinate| coordinate * factor }
        scene.marks.each do |mark|
          if mark[:type] == :circle && !mark[:opacity]
            key = [mark[:series_index], mark[:cx].floor, mark[:cy].floor, mark[:r]]
            next if seen[key]

            seen[key] = true
          end
          draw(image, mark, factor, clip: mark[:unclipped] ? nil : clip, fonts:)
        end
        downsample(image)
      end

      # Each part is a scene and its position on the page.
      def render_page(width, height, parts, background:, scale: 1)
        images = parts.map { |scene, _x, _y| render(scene, scale:) }
        scale = Integer(scale)
        page = Tessel::Image.new(width * scale, height * scale, fill: background)
        parts.zip(images) { |(_scene, x, y), image| page.blit(image, x * scale, y * scale) }
        page
      end

      def encode(image)
        require_dependencies
        Tessel::PNG.encode(image)
      end

      def require_dependencies
        require "tessel"
        require "glyphic"
      rescue LoadError => e
        raise LoadError, "PNG output requires tessel and glyphic; install them with `gem install tessel glyphic` (#{e.message})", cause: e
      end
      private_class_method :require_dependencies

      def color(value)
        text = value.to_s
        text = Theme::NAMED_COLORS.fetch(text.downcase, text)
        hex = text.delete_prefix("#")
        hex = hex.chars.flat_map { |digit| [digit, digit] }.join if [3, 4].include?(hex.length)
        raise ArgumentError, "unsupported PNG color: #{value}" unless [6, 8].include?(hex.length) && hex.match?(/\A[\da-fA-F]+\z/)

        channels = hex.scan(/../).map { |part| part.to_i(16) }
        channels << 255 if channels.length == 3
        channels
      end
      private_class_method :color

      # Tessel reads a color faster from its bytes. Before 0.3.0, it took bytes that start like "#" for a color name.
      def packed(channels)
        channels.first == "#".ord ? channels : channels.pack("C4").freeze
      end
      private_class_method :packed

      def draw(image, element, factor, fonts:, clip: nil)
        case element[:type]
        when :rect
          rect(image, element, factor, clip)
        when :line
          Raster::Stroker.draw(image, element, factor, clip)
        when :polygon
          Raster::PathFiller.fill(image, Raster.thin(element[:points].map { |point| point.map { |value| value * factor } }), color(element[:fill]),
                                  clip: scaled_clip(clip), opacity: element[:opacity] || 1)
        when :circle
          circle(image, element, factor)
        when :text
          text(image, element, factor, clip, fonts)
        end
      end
      private_class_method :draw

      def rect(image, element, factor, clip)
        x = (element[:x] * factor).round
        y = (element[:y] * factor).round
        width = (element[:width] * factor).round
        height = (element[:height] * factor).round
        if clip
          left, top, right, bottom = clip.map(&:round)
          x0 = [x, left].max
          y0 = [y, top].max
          x1 = [x + width, right].min
          y1 = [y + height, bottom].min
          return if x0 >= x1 || y0 >= y1

          x = x0
          y = y0
          width = x1 - x0
          height = y1 - y0
        end
        image.fill_rect(x, y, width, height, color(element[:fill]), blend: :alpha)
      end
      private_class_method :rect

      def circle(image, element, factor)
        cx = element[:cx] * factor
        cy = element[:cy] * factor
        radius = element[:r] * factor
        pixels = color(element[:fill])
        pixels = [*pixels.first(3), (pixels[3] * element[:opacity]).round] if element[:opacity]
        border = color(element[:stroke]) if element[:stroke] && element[:stroke_width].to_f.positive?
        if border
          stroke_radius = element[:stroke_width] * factor / 2
          circle_pixels(image, cx, cy, radius + stroke_radius, border)
          circle_pixels(image, cx, cy, [radius - stroke_radius, 0].max, pixels)
        else
          circle_pixels(image, cx, cy, radius, pixels)
        end
      end
      private_class_method :circle

      def circle_pixels(image, cx, cy, radius, pixels, clip = nil)
        pixels = packed(pixels)
        top = [0, (cy - radius).floor].max
        bottom = [image.height - 1, (cy + radius).ceil].min
        if clip
          top = [top, clip[1].floor].max
          bottom = [bottom, clip[3].ceil - 1].min
        end
        (top..bottom).each do |y|
          dy = y + 0.5 - cy
          half_width = Math.sqrt([(radius * radius) - (dy * dy), 0].max)
          left = [0, (cx - half_width).ceil].max
          right = [image.width - 1, (cx + half_width).floor].min
          if clip
            left = [left, clip[0].floor].max
            right = [right, clip[2].ceil - 1].min
          end
          image.fill_rect(left, y, right - left + 1, 1, pixels, blend: :alpha) if left <= right
        end
      end
      private_class_method :circle_pixels

      def text(image, element, factor, clip, fonts)
        string = element[:text].to_s
        return if string.empty?

        mask, ascent = text_mask(string, element[:size] || 12, factor, color(element[:fill]), fonts)
        anchor = { start: 0, middle: mask.width / 2.0, end: mask.width }.fetch(element[:anchor] || :start)
        pivot_x = element[:x] * factor
        pivot_y = element[:y] * factor
        return blit_mask(image, mask, (pivot_x + 0.5 - anchor).round, (pivot_y + 0.5 - ascent).round, clip) unless element[:rotate]

        angle = element[:rotate] * Math::PI / 180
        cosine = Math.cos(angle)
        sine = Math.sin(angle)
        bytes = mask.bytes
        mask.height.times do |row|
          mask.width.times do |column|
            next if bytes.getbyte((((row * mask.width) + column) * 4) + 3).zero?

            local_x = column + 0.5 - anchor
            local_y = row + 0.5 - ascent
            x = (pivot_x + (local_x * cosine) - (local_y * sine)).round
            y = (pivot_y + (local_x * sine) + (local_y * cosine)).round
            next if clip && !(x >= clip[0] && x < clip[2] && y >= clip[1] && y < clip[3])

            image.blit(mask, x, y, sx: column, sy: row, w: 1, h: 1)
          end
        end
      end
      private_class_method :text

      def blit_mask(image, mask, x, y, clip)
        left, top, right, bottom = clip || [0, 0, image.width, image.height]
        sx = [left - x, 0].max
        sy = [top - y, 0].max
        image.blit(mask, x + sx, y + sy, sx:, sy:, w: [mask.width, right - x].min - sx, h: [mask.height, bottom - y].min - sy)
      end
      private_class_method :blit_mask

      def warn_of_missing_characters(scene)
        texts = (scene.elements + scene.marks).filter_map { |element| element[:text].to_s.unicode_normalize if element[:type] == :text && !element[:text].to_s.ascii_only? }
        return if texts.empty?

        font = TextMetrics.font_for
        missing = texts.join.gsub(/[\p{C}\p{M}\s]/, "").each_char.uniq.reject { |character| font.glyph?(character) }
        return if missing.empty?

        search = " Find one with: glyphic fonts --for '#{missing.first(10).join}'" if Glyphic.respond_to?(:system_fonts)
        warn "Inkplot draws #{Inkplot.config.font ? "boxes" : "?"} for #{missing.first(10).join(" ")} in PNG files; set Inkplot.config.font to a font with these characters.#{search}"
      end
      private_class_method :warn_of_missing_characters

      def text_mask(string, size, factor, pixels, fonts)
        if Inkplot.config.font
          font_size = [1, (size * factor).round].max
          font = fonts[[Inkplot.config.font, font_size]] ||= Glyphic.load(Inkplot.config.font, size: font_size, antialias: true)
          width, height = font.measure(string)
          mask = Tessel::Image.new([1, width].max, [1, height].max)
          font.draw(mask, 0, 0, string, color: pixels)
          [mask, font.ascent]
        else
          font = fonts[:default] ||= Glyphic.default
          mask = font.render(string, color: pixels)
          ratio = size * factor / font.line_height
          width = [1, (mask.width * ratio).round].max
          height = [1, (mask.height * ratio).round].max
          mask = mask.scale_nearest(width, height)
          [mask, (font.ascent * ratio).round]
        end
      end
      private_class_method :text_mask

      def scaled_clip(clip)
        clip&.map(&:round)
      end
      private_class_method :scaled_clip

      def downsample(image)
        width = image.width / ANTIALIAS
        height = image.height / ANTIALIAS
        source = image.bytes
        row_size = image.width * 4
        tile_size = TILE * ANTIALIAS * 4
        # Most of a chart repeats a few tiles, so each distinct tile is averaged once.
        tiles = Hash.new { |cache, key| cache[key] = downsample_tile(key) }
        previous_block = nil
        row = nil
        output = String.new(capacity: width * height * 4, encoding: Encoding::BINARY)
        height.times do |y|
          block = source.byteslice(y * row_size * ANTIALIAS, row_size * ANTIALIAS)
          unless block == previous_block
            row = String.new(capacity: width * 4, encoding: Encoding::BINARY)
            0.step(row_size - 1, tile_size) do |left|
              size = [tile_size, row_size - left].min
              row << tiles[block.byteslice(left, size) << block.byteslice(row_size + left, size)]
            end
            previous_block = block
          end
          output << row
        end
        Tessel::Image.from_rgba(width, height, output)
      end
      private_class_method :downsample

      # Averages a strip of 2x2 blocks. The upper pixel row comes first in the bytes.
      def downsample_tile(bytes)
        pixels = bytes.unpack("N*")
        lower = pixels.length / 2
        Array.new(lower / 2) do |x|
          left = x * 2
          a = pixels[left]
          b = pixels[left + 1]
          c = pixels[lower + left]
          d = pixels[lower + left + 1]
          if a == b && a == c && a == d
            a.nobits?(0xff) ? 0 : a
          elsif (a & b & c & d).allbits?(0xff)
            # Two channels at a time, each with room for the sum of four.
            even = (a & 0xff00ff) + (b & 0xff00ff) + (c & 0xff00ff) + (d & 0xff00ff) + 0x20002
            odd = ((a >> 8) & 0xff00ff) + ((b >> 8) & 0xff00ff) + ((c >> 8) & 0xff00ff) + ((d >> 8) & 0xff00ff) + 0x20002
            ((even >> 2) & 0xff00ff) | (((odd >> 2) & 0xff00ff) << 8)
          else
            average([a, b, c, d])
          end
        end.pack("N*")
      end
      private_class_method :downsample_tile

      # Colors count as much as their alpha.
      def average(pixels)
        red = green = blue = alpha = 0
        pixels.each do |pixel|
          weight = pixel & 0xff
          red += (pixel >> 24) * weight
          green += ((pixel >> 16) & 0xff) * weight
          blue += ((pixel >> 8) & 0xff) * weight
          alpha += weight
        end
        return 0 if alpha.zero?

        ((red.to_f / alpha).round << 24) | ((green.to_f / alpha).round << 16) | ((blue.to_f / alpha).round << 8) | (alpha.to_f / pixels.length).round
      end
      private_class_method :average
    end

    module Raster
      module_function

      # Points that follow each other inside one pixel column cover the same pixels as the first, highest, lowest, and last of them.
      def thin(points)
        points.chunk_while { |(first, _), (second, _)| first.floor == second.floor }.flat_map do |run|
          next run if run.length < 5

          heights = run.map(&:last)
          [0, *heights.minmax.map { |height| heights.index(height) }, run.length - 1].uniq.sort.map { |index| run[index] }
        end
      end

      module PathFiller
        module_function

        def fill(image, points, color, clip: nil, opacity: 1)
          return if points.length < 3

          min_y = [points.map(&:last).min.floor, 0].max
          max_y = [points.map(&:last).max.ceil, image.height].min
          clip_top, clip_bottom = clip ? [clip[1], clip[3]] : [0, image.height]
          min_y = [min_y, clip_top].max
          max_y = [max_y, clip_bottom].min
          rgba = color.dup
          rgba[3] = (rgba[3] * opacity).round
          return if min_y >= max_y

          rows = Array.new(max_y - min_y) { [] }
          points.each_with_index do |(x0, y0), index|
            x1, y1 = points[(index + 1) % points.length]
            top, bottom = [y0, y1].minmax
            # Pixel rows are crossed at their center.
            [(top - 0.5).ceil, min_y].max.upto([(bottom - 0.5).ceil, max_y].min - 1) do |y|
              rows[y - min_y] << [x0 + ((y + 0.5 - y0) * (x1 - x0) / (y1 - y0)), y1 > y0 ? 1 : -1]
            end
          end
          rows.each.with_index(min_y) do |crossings, y|
            crossings.sort_by!(&:first)
            winding = 0
            start = nil
            crossings.each do |x, direction|
              previous = winding
              winding += direction
              start = x if previous.zero? && !winding.zero?
              next unless !previous.zero? && winding.zero? && start

              left = [0, (start - 0.5).ceil].max
              right = [image.width, (x - 0.5).ceil].min
              if clip
                left = [left, (clip[0] - 0.5).ceil].max
                right = [right, (clip[2] - 0.5).ceil].min
              end
              image.fill_rect(left, y, right - left, 1, rgba, blend: :alpha) if left < right
              start = nil
            end
          end
        end

        # Fills a triangle or the rectangle around a line. Its sides cross each pixel row twice or not at all,
        # so the second crossing completes the row.
        def convex(image, points, rgba, clip: nil)
          clip_left, clip_top, clip_right, clip_bottom = clip || [0, 0, image.width, image.height]
          top = [points.map(&:last).min.floor, 0, clip_top].max
          bottom = [points.map(&:last).max.ceil, image.height, clip_bottom].min
          return if top >= bottom

          crossings = Array.new(bottom - top)
          points.each_with_index do |(x1, y1), index|
            x0, y0 = points[index - 1]
            across = x1 - x0
            down = y1 - y0
            upper, lower = down.positive? ? [y0, y1] : [y1, y0]
            y = [(upper - 0.5).ceil, top].max
            finish = [(lower - 0.5).ceil, bottom].min
            while y < finish
              x = x0 + ((y + 0.5 - y0) * across / down)
              if (other = crossings[y - top])
                start, stop = x < other ? [x, other] : [other, x]
                left = [clip_left, 0, (start - 0.5).ceil].max
                right = [clip_right, image.width, (stop - 0.5).ceil].min
                image.fill_rect(left, y, right - left, 1, rgba, blend: :alpha) if left < right
              else
                crossings[y - top] = x
              end
              y += 1
            end
          end
        end
      end

      module Stroker
        module_function

        def draw(image, element, factor, clip)
          points = element[:points].map { |x, y| [x * factor, y * factor] }
          return if points.length < 2

          points = Raster.thin(points) unless element[:dash]
          width = (element[:width] || 1) * factor
          color = PNG.send(:color, element[:stroke])
          rgba = PNG.send(:packed, color)
          inside = PNG.send(:scaled_clip, clip)
          segments = element[:dash] ? dashed(points, 5 * factor, 4 * factor) : points.each_cons(2).to_a
          segments.each do |first, last|
            polygon = segment_polygon(first, last, width)
            PathFiller.convex(image, polygon, rgba, clip: inside) unless polygon.empty?
          end
          return if element[:dash]

          cap = (element[:cap] || :butt).to_sym
          join = (element[:join] || :miter).to_sym
          [points.first, points.last].each { |x, y| PNG.send(:circle_pixels, image, x, y, width / 2, color, clip) } if cap == :round
          case join
          when :round
            points[1...-1].each { |x, y| PNG.send(:circle_pixels, image, x, y, width / 2, color, clip) }
          when :miter
            points.each_cons(3) { |previous, current, following| miter_join(image, previous, current, following, width, rgba, inside) }
          when :bevel
            points.each_cons(3) { |previous, current, following| bevel_join(image, previous, current, following, width, rgba, inside) }
          end
        end

        def segment_polygon(first, last, width)
          dx = last[0] - first[0]
          dy = last[1] - first[1]
          length = Math.sqrt((dx * dx) + (dy * dy))
          return [] if length.zero?

          nx = -dy * width / (2 * length)
          ny = dx * width / (2 * length)
          [[first[0] + nx, first[1] + ny], [last[0] + nx, last[1] + ny], [last[0] - nx, last[1] - ny], [first[0] - nx, first[1] - ny]]
        end
        private_class_method :segment_polygon

        def miter_join(image, previous, current, following, width, color, clip)
          first = unit(previous, current)
          second = unit(current, following)
          return unless first && second

          cross = (first[0] * second[1]) - (first[1] * second[0])
          return if cross.abs < 1e-9

          half = width / 2
          first_normal = [-first[1], first[0]]
          second_normal = [-second[1], second[0]]
          [-1, 1].each do |side|
            a = [current[0] + (first_normal[0] * half * side), current[1] + (first_normal[1] * half * side)]
            b = [current[0] + (second_normal[0] * half * side), current[1] + (second_normal[1] * half * side)]
            t = (((b[0] - a[0]) * second[1]) - ((b[1] - a[1]) * second[0])) / cross
            corner = [a[0] + (first[0] * t), a[1] + (first[1] * t)]
            corner = current if Math.hypot(corner[0] - current[0], corner[1] - current[1]) > width * 4
            PathFiller.convex(image, [a, corner, b], color, clip:)
          end
        end
        private_class_method :miter_join

        def unit(first, last)
          dx = last[0] - first[0]
          dy = last[1] - first[1]
          length = Math.hypot(dx, dy)
          length.zero? ? nil : [dx / length, dy / length]
        end
        private_class_method :unit

        def bevel_join(image, previous, current, following, width, color, clip)
          first = unit(previous, current)
          second = unit(current, following)
          return unless first && second

          first_normal = [-first[1], first[0]]
          second_normal = [-second[1], second[0]]
          [-1, 1].each do |side|
            a = [current[0] + (first_normal[0] * width * side / 2), current[1] + (first_normal[1] * width * side / 2)]
            b = [current[0] + (second_normal[0] * width * side / 2), current[1] + (second_normal[1] * width * side / 2)]
            PathFiller.convex(image, [current, a, b], color, clip:)
          end
        end
        private_class_method :bevel_join

        def dashed(points, dash, gap)
          result = []
          on = true
          remaining = dash
          points.each_cons(2) do |first, last|
            dx = last[0] - first[0]
            dy = last[1] - first[1]
            length = Math.sqrt((dx * dx) + (dy * dy))
            next if length.zero?

            position = 0.0
            while position < length
              step = [remaining, length - position].min
              if on && step.positive?
                start = [first[0] + (dx * position / length), first[1] + (dy * position / length)]
                finish = [first[0] + (dx * (position + step) / length), first[1] + (dy * (position + step) / length)]
                result << [start, finish]
              end
              position += step
              remaining -= step
              if remaining <= 1e-9
                on = !on
                remaining = on ? dash : gap
              end
            end
          end
          result
        end
        private_class_method :dashed
      end
    end
  end
end
