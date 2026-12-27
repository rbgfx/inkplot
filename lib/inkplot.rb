# frozen_string_literal: true

require_relative "inkplot/version"
require_relative "inkplot/core"
require_relative "inkplot/pie"
require_relative "inkplot/renderers/svg"
require_relative "inkplot/renderers/png"

module Inkplot
  class Error < StandardError; end

  class Config
    attr_accessor :font
  end

  Series = Struct.new(:type, :points, :label, :color, :options, keyword_init: true)
  Scene = Struct.new(:width, :height, :background, :clip, :marks, :elements, keyword_init: true)

  class << self
    def config = @config ||= Config.new

    def plot(width: 640, height: 360, theme: :light, **)
      builder = Builder.new(width: width, height: height, theme: theme, **)
      yield builder if block_given?
      Chart.new(builder)
    end

    def line(data, values = nil, x: nil, y: nil, error: nil, color: nil, title: nil, x_label: nil, y_label: nil, **)
      quick(:line, data, values, x:, y:, error:, color:, title:, x_label:, y_label:, **)
    end

    def scatter(data, values = nil, x: nil, y: nil, size: nil, error: nil, color: nil, title: nil, x_label: nil, y_label: nil, **)
      quick(:scatter, data, values, x:, y:, size:, error:, color:, title:, x_label:, y_label:, **)
    end

    def area(data, values = nil, x: nil, y: nil, color: nil, title: nil, x_label: nil, y_label: nil, **)
      quick(:area, data, values, x:, y:, color:, title:, x_label:, y_label:, **)
    end

    def bar(data, values = nil, x: nil, y: nil, error: nil, color: nil, title: nil, x_label: nil, y_label: nil, **)
      quick(:bar, data, values, x:, y:, error:, color:, title:, x_label:, y_label:, **)
    end

    def box(data, values = nil, x: nil, y: nil, title: nil, x_label: nil, y_label: nil, **options)
      chart_options, mark_options = options.partition { |key, _| %i[width height theme].include?(key) }.map(&:to_h)
      builder = Builder.new(**chart_options, title:, x_label:, y_label:)
      data = Data.rows(data, x:, y:).group_by { |row| row[:x] }.transform_values { |rows| rows.map { |row| row[:y] } } if values.nil? && Data.records?(data)
      builder.box(data, values, **mark_options)
      Chart.new(builder)
    end

    def heatmap(data, x: nil, y: nil, value: nil, title: nil, x_label: nil, y_label: nil, **options)
      chart_options, mark_options = options.partition { |key, _| %i[width height theme].include?(key) }.map(&:to_h)
      builder = Builder.new(**chart_options, title:, x_label:, y_label:)
      builder.heatmap(data, x:, y:, value:, **mark_options)
      Chart.new(builder)
    end

    def histogram(data, bins: :auto, title: nil, x_label: nil, y_label: nil, **options)
      chart_options, mark_options = options.partition { |key, _| %i[width height theme].include?(key) }.map(&:to_h)
      builder = Builder.new(**chart_options, title:, x_label:, y_label:)
      builder.histogram(data, bins:, **mark_options)
      Chart.new(builder)
    end

    # With hole: 0.6, the pie is a ring.
    def pie(data, values = nil, x: nil, y: nil, **) = Pie.new(Data.points(data, values, x:, y:), **)

    # Arranges charts in rows, from left to right. With shared, all of them have the same axes.
    def grid(charts, columns: 2, title: nil, shared: false) = Grid.new(charts, columns:, title:, shared:)

    def sparkline(values)
      values = values.filter_map { |value| Data.number(value) }
      return "" if values.empty?

      low, high = values.minmax
      glyphs = "▁▂▃▄▅▆▇█"
      return glyphs[3] * values.length if low == high

      values.map { |value| glyphs[((value - low) / (high - low) * 7).round] }.join
    end

    private

    def quick(type, data, values = nil, x:, y:, size: nil, error: nil, color: nil, title: nil, x_label: nil, y_label: nil, **options)
      chart_options, mark_options = options.partition { |key, _| %i[width height theme].include?(key) }.map(&:to_h)
      builder = Builder.new(**chart_options, title:, x_label:, y_label:)
      if color && Data.records?(data) && Data.column?(data, color)
        rows = Data.rows(data, x:, y:, size:, group: color)
        rows = Data.with_errors(rows, data, error) if error
        rows.group_by { |point| point[:group] }.each do |group, points|
          builder.add(type, points, label: group.to_s, **mark_options)
        end
      else
        points = Data.points(data, values, x:, y:, size:)
        points = Data.with_errors(points, data, error) if error
        builder.add(type, points, color:, **mark_options)
      end
      Chart.new(builder)
    end
  end
end
