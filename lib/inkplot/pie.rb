# frozen_string_literal: true

module Inkplot
  # The shares of a whole, clockwise from the top. A list beside the pie names them, so that the names of small slices
  # do not overlap.
  class Pie < Chart
    ROW = 18
    MARGIN = 18
    private_constant :ROW, :MARGIN

    def initialize(points, hole: 0, **)
      super(Builder.new(**))
      raise ArgumentError, "hole must be a number from 0 to less than 1" unless hole.is_a?(Numeric) && hole >= 0 && hole < 1

      @hole = hole
      @points = points.select { |point| point[:y] }
      raise ArgumentError, "a pie cannot show negative values" if @points.any? { |point| point[:y].negative? }

      @total = @points.sum { |point| point[:y] }
      raise ArgumentError, "a pie needs a positive value" unless @total.positive?

      warn "Inkplot cycles its eight-color palette after eight slices." if @points.length > Theme::PALETTE.length
    end

    def scene(width:, height:)
      width = Integer(width)
      height = Integer(height)
      raise ArgumentError, "chart dimensions must be at least 120×100" if width < 120 || height < 100

      colors = Theme.colors(builder.theme)
      top = builder.title_text ? 40 : MARGIN
      names = @points.map { |point| "#{Tooltip.value(point[:x])} (#{percent(point)})" }
      list_width = [names.map { |name| TextMetrics.width(name, 11) }.max.ceil, width / 2].min + 22
      room = [width - list_width - (MARGIN * 3), height - top - MARGIN]
      radius = room.min / 2.0
      raise ArgumentError, "chart dimensions are too small for the slices" if radius < 10 || @points.length * ROW > room.last

      left = (width - list_width - MARGIN - (radius * 2)) / 2
      middle = top + (room.last / 2.0)
      elements = [{ type: :rect, x: 0, y: 0, width:, height:, fill: colors[:background] }]
      elements << { type: :text, x: width / 2.0, y: 22, text: TextMetrics.fit(builder.title_text, width - 40, 15), fill: colors[:foreground], anchor: :middle, size: 15 } if builder.title_text
      names.each_with_index do |name, index|
        x = left + (radius * 2) + MARGIN
        y = middle + ((index - (names.length / 2.0)) * ROW)
        elements << { type: :rect, x:, y: y + 3, width: 12, height: 12, fill: Theme.series_color(index, builder.theme) }
        elements << { type: :text, x: x + 20, y: y + 13, text: TextMetrics.fit(name, list_width - 22, 11), fill: colors[:foreground], anchor: :start, size: 11 }
      end
      Scene.new(width:, height:, background: colors[:background], clip: [0, 0, width, height], marks: slices(left + radius, middle, radius, colors[:background]), elements:)
    end

    private

    def percent(point)
      share = point[:y] * 100 / @total
      share.positive? && share < 0.5 ? "<1%" : "#{share.round}%"
    end

    def slices(center_x, center_y, radius, background)
      place = ->(turn, distance) { [center_x + (Math.sin(turn * 2 * Math::PI) * distance), center_y - (Math.cos(turn * 2 * Math::PI) * distance)] }
      start = 0.0
      drawn = @points.each_with_index.select { |point, _index| point[:y].positive? }
      marks = drawn.map do |point, index|
        finish = start + (point[:y] / @total)
        steps = [((finish - start) * 180).ceil, 1].max
        turns = (0..steps).map { |step| start + ((finish - start) * step / steps) }
        start = finish
        points = turns.map { |turn| place.call(turn, radius) } + (@hole.zero? ? [[center_x, center_y]] : turns.reverse.map { |turn| place.call(turn, radius * @hole) })
        { type: :polygon, class: "pie-slice", series_index: index, points:, fill: Theme.series_color(index, builder.theme),
          title: "#{Tooltip.point(point, nil)} (#{percent(point)})" }
      end
      return marks if marks.one?

      turn = 0.0
      shares = drawn.map { |point, _index| point[:y] / @total }
      gaps = shares.each_with_index.filter_map do |share, index|
        points = [place.call(turn, radius * @hole), place.call(turn, radius + 1)]
        turn += share
        # A gap would cover a slice that is not wider.
        { type: :line, class: "pie-gap", points:, stroke: background, width: 1.5 } if [share, shares[index - 1]].min * 2 * Math::PI * radius > 4
      end
      marks + gaps
    end
  end
end
