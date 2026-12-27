# frozen_string_literal: true

require "cgi/escape"

module Inkplot
  module Renderers
    module SVG
      XML_FORBIDDEN = "\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF"
      SYSTEM_FONTS = "system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif, 'Noto Sans CJK JP'"
      private_constant :XML_FORBIDDEN, :SYSTEM_FONTS

      module_function

      def render(scene) = document(scene.width, scene.height, [scene], content(scene))

      # Each part is a scene and its position on the page.
      def render_page(width, height, parts, background:)
        body = [element_svg({ type: :rect, x: 0, y: 0, width:, height:, fill: background })]
        parts.each { |scene, x, y| body.push(%(<g class="chart" transform="translate(#{n(x)} #{n(y)})">), *content(scene), "</g>") }
        document(width, height, parts.map(&:first), body)
      end

      def document(width, height, scenes, body)
        [%(<?xml version="1.0" encoding="UTF-8"?>),
         %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{width} #{height}" width="#{width}" height="#{height}" role="img" class="inkplot">),
         "<defs>", *scenes.map { |scene| clip_path(scene.clip) }.uniq, "</defs>", *body, "</svg>"].join
      end

      def clip_path(clip)
        x, y, right, bottom = clip
        %(<clipPath id="#{clip_id(clip)}"><rect x="#{n(x)}" y="#{n(y)}" width="#{n(right - x)}" height="#{n(bottom - y)}"/></clipPath>)
      end

      # Ids are shared by all charts inside one HTML page, so equal ids have to mean equal areas.
      def clip_id(clip) = "plot-clip-#{clip.map { |edge| n(edge) }.join("-")}"

      def content(scene)
        output = scene.elements.filter_map { |element| element_svg(element) }
        output << %(<g class="series-marks">)
        # Circles and error bars are drawn whole at the edge of the plot. Other marks are clipped.
        scene.marks.chunk_while { |a, b| a[:series_index] == b[:series_index] && whole?(a) == whole?(b) }.each do |marks|
          series = marks.first[:series_index]
          names = %( class="series series-#{series}" data-series="#{series}") if series
          clip = %( clip-path="url(##{clip_id(scene.clip)})") unless whole?(marks.first)
          output << "<g#{names}#{clip}>"
          output.concat(marks.filter_map { |mark| element_svg(mark) })
          output << "</g>"
        end
        output << "</g>"
      end

      def whole?(mark) = mark[:type] == :circle || mark[:unclipped] == true

      def element_svg(element)
        svg = shape_svg(element)
        return svg unless svg && element[:title]

        title = "<title>#{escape(element[:title])}</title>"
        element[:type] == :text ? svg.sub(">") { ">#{title}" } : "#{svg.delete_suffix("/>")}>#{title}</#{svg[/\w+/]}>"
      end

      def escape(text) = CGI.escapeHTML(text.to_s.delete(XML_FORBIDDEN))

      def shape_svg(element)
        case element[:type]
        when :rect
          klass = element[:class] ? %( class="#{attr(element[:class])}") : ""
          %(<rect#{klass} x="#{n(element[:x])}" y="#{n(element[:y])}" width="#{n(element[:width])}" height="#{n(element[:height])}" fill="#{attr(element[:fill])}"/>)
        when :line
          points = element[:points]
          return if points.length < 2

          d = "M #{n(points[0][0])} #{n(points[0][1])} " + points.drop(1).map { |px, py| "L #{n(px)} #{n(py)}" }.join(" ")
          dash = element[:dash] ? %( stroke-dasharray="5 4") : ""
          cap = element[:cap] ? %( stroke-linecap="#{attr(element[:cap])}") : ""
          join = element[:join] ? %( stroke-linejoin="#{attr(element[:join])}") : ""
          %(<path class="#{attr(element[:class] || 'mark-line')}" d="#{d}" fill="none" stroke="#{attr(element[:stroke])}" stroke-width="#{n(element[:width] || 1)}"#{dash}#{cap}#{join}/>)
        when :polygon
          points = element[:points]
          commands = points.drop(1).map { |px, py| "L #{n(px)} #{n(py)}" }.join(" ")
          d = "M #{n(points[0][0])} #{n(points[0][1])} #{commands} Z"
          %(<path class="#{attr(element[:class] || 'mark-area')}" d="#{d}" fill="#{attr(element[:fill])}" fill-opacity="#{n(element[:opacity] || 1)}"/>)
        when :circle
          opacity = element[:opacity] ? %( fill-opacity="#{n(element[:opacity])}") : ""
          %(<circle class="#{attr(element[:class] || 'mark-point')}" cx="#{n(element[:cx])}" cy="#{n(element[:cy])}" r="#{n(element[:r])}" fill="#{attr(element[:fill])}"#{opacity} stroke="#{attr(element[:stroke] || 'none')}" stroke-width="#{n(element[:stroke_width] || 0)}"/>)
        when :text
          text = escape(element[:text])
          rotate = element[:rotate] ? %( transform="rotate(#{n(element[:rotate])} #{n(element[:x])} #{n(element[:y])})") : ""
          anchor = { start: "start", middle: "middle", end: "end" }.fetch(element[:anchor] || :start)
          %(<text x="#{n(element[:x])}" y="#{n(element[:y])}" fill="#{attr(element[:fill])}" text-anchor="#{anchor}" font-size="#{n(element[:size] || 12)}" font-family="#{font_family}"#{rotate}>#{text}</text>)
        end
      end

      # A viewer finds installed fonts by their names, but not the files of others.
      def font_family
        names = [*Inkplot.config.font].map(&:to_s).grep_v(%r{[/\\]|\.\w+\z})
        [*names.map { |name| attr("'#{name.delete("'")}'").gsub("&#39;", "'") }, SYSTEM_FONTS].join(", ")
      end

      def attr(value)
        CGI.escapeHTML(value.to_s)
      end

      def n(value)
        number = Float(value || 0)
        formatted = format("%.2f", number).sub(/0+\z/, "").sub(/\.\z/, "")
        formatted == "-0" ? "0" : formatted
      end
    end
  end
end
