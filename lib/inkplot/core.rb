# frozen_string_literal: true

require "date"
require "time"

module Inkplot
  module Data
    module_function

    def number(value)
      return nil if value.nil?
      return value.to_f if value.is_a?(Numeric) && value.to_f.finite?

      Float(value, exception: false)&.then { |number| number.finite? ? number : nil }
    rescue RangeError
      nil
    end

    def points(data, values = nil, x: nil, y: nil, size: nil)
      if values
        xs = Array(data)
        ys = Array(values)
        raise ArgumentError, "x and y must have the same number of values" unless xs.length == ys.length

        sizes = size.is_a?(Array) ? size : Array.new(xs.length, size)
        return xs.each_index.map { |index| { x: xs[index], y: number(ys[index]), size: number(sizes[index]) } }
      end
      if data.is_a?(Hash) && x && y
        x_values = value(data, x)
        y_values = value(data, y)
        return points(x_values, y_values, size: size && value(data, size)) if x_values && y_values
      end
      return data.map { |key, value| { x: key, y: number(value) } } if data.is_a?(Hash)
      return rows(data, x:, y:, size:) if records?(data)
      return data.map { |x_value, y_value| { x: x_value, y: number(y_value) } } if data.is_a?(Array) && data.first.is_a?(Array) && data.first.length == 2

      Array(data).each_with_index.map { |value, index| { x: index, y: number(value) } }
    end

    # Adds the ends of the error bar to each point.
    def with_errors(points, data, errors)
      errors = column(data, errors) if errors.is_a?(Symbol) || errors.is_a?(String)
      errors = Array.new(points.length, errors) if errors.is_a?(Numeric)
      raise ArgumentError, "error must be a number, a record key, or an array with one value for each point" unless errors.is_a?(Array) && errors.length == points.length

      points.zip(errors).map do |point, error|
        minus, plus = (error.is_a?(Array) ? error : [error, error]).map { |value| number(value) }
        raise ArgumentError, "error values must not be negative" if [minus, plus].compact.any?(&:negative?)

        point[:y] && (minus || plus) ? point.merge(low: point[:y] - (minus || 0), high: point[:y] + (plus || 0)) : point
      end
    end

    def column(data, key)
      data.is_a?(Hash) ? value(data, key) : data.map { |row| value(row.to_h, key) }
    end

    def column?(data, key) = key?(data.first.to_h, key)
    def key?(record, key) = record.key?(key) || record.key?(key.is_a?(Symbol) ? key.to_s : key.to_sym)

    def records?(data)
      first = data.first if data.is_a?(Array)
      first&.then { |row| row.is_a?(Hash) || (row.respond_to?(:to_h) && !row.is_a?(Array)) } || (data.respond_to?(:headers) && data.respond_to?(:each))
    end

    def rows(data, x: nil, y: nil, size: nil, group: nil)
      source = data.respond_to?(:headers) && data.respond_to?(:each) ? data : Array(data)
      records = source.map { |row| row.respond_to?(:to_h) ? row.to_h : row }
      [x, y, size, group].select { |key| key.is_a?(Symbol) || key.is_a?(String) }.each { |key| check_column(records, key) }
      records.map do |record|
        x_key = x || record.keys[0]
        y_key = y || record.keys[1]
        { x: value(record, x_key), y: number(value(record, y_key)), size: number(value(record, size)), group: value(record, group) }
      end
    end

    def check_column(records, key)
      return if records.empty? || records.any? { |record| key?(record, key) }

      raise ArgumentError, "the data have no column #{key.inspect}; the columns are #{records.first.keys.map(&:inspect).join(", ")}"
    end

    def value(record, key)
      return nil if key.nil?
      return record[key] if record.key?(key)

      alternate = key.is_a?(Symbol) ? key.to_s : key.to_sym
      record[alternate]
    rescue NoMethodError
      nil
    end
  end

  module Heatmap
    module_function

    # Accepts a hash of rows that map column names to values, or records with named columns.
    def points(data, x: nil, y: nil, value: nil)
      cells = if x && y && value && Data.records?(data)
                Data.rows(data, x:, y: value, group: y).map { |row| { x: row[:x], y: row[:group], value: row[:y] } }
              elsif data.is_a?(Hash) && data.any? && data.values.all?(Hash)
                data.flat_map { |row, columns| columns.map { |column, cell| { x: column, y: row, value: Data.number(cell) } } }
              else
                raise ArgumentError, "heatmap needs a hash of rows such as { row => { column => value } }, or records with x:, y:, and value:"
              end
      cells = cells.reject { |cell| cell[:x].nil? || cell[:y].nil? }
      raise ArgumentError, "heatmap needs at least one finite numeric value" unless cells.any? { |cell| cell[:value] }

      repeated = cells.group_by { |cell| [cell[:x], cell[:y]] }.find { |_, group| group.length > 1 }&.first
      raise ArgumentError, "heatmap has more than one value for x #{repeated[0].inspect} and y #{repeated[1].inspect}" if repeated

      cells
    end
  end

  module Histogram
    module_function

    def points(values, bins)
      values = Array(values).filter_map { |value| Data.number(value) }
      raise ArgumentError, "histogram needs at least one finite numeric value" if values.empty?

      edges = edges(values, bins)
      counts = Array.new(edges.length - 1, 0)
      values.each do |value|
        upper = edges.bsearch_index { |edge| edge > value }
        index = value == edges.last ? counts.length - 1 : upper && (upper - 1)
        counts[index] += 1 if index&.between?(0, counts.length - 1)
      end
      counts.each_index.map do |index|
        left, right = edges[index, 2]
        span = right - left
        center = span.finite? ? left + (span / 2.0) : (left / 2.0) + (right / 2.0)
        { x: center, x0: left, x1: right, y: counts[index] }
      end
    end

    def edges(values, bins)
      return validate_edges(bins) if bins.is_a?(Array)

      low, high = values.minmax
      if low == high
        lower = low - 0.5
        upper = high + 0.5
        low = lower.finite? && lower < low ? lower : low.prev_float
        high = upper.finite? && upper > high ? upper : high.next_float
        low = values.first unless low.finite?
        high = values.first unless high.finite?
      end
      count = if bins == :auto
                sturges = (Math.log2(values.length) + 1).ceil
                width = 2 * (quantile(values, 0.75) - quantile(values, 0.25)) / (values.length**(1.0 / 3))
                fd_count = ((high - low) / width).ceil if width.positive? && width.finite?
                fd_count && fd_count <= values.length ? fd_count : sturges
              elsif bins.is_a?(Integer) && bins.positive?
                bins
              else
                raise ArgumentError, "bins must be :auto, a positive Integer, or an increasing edge Array"
              end
      count = count.clamp(1, values.length) if bins == :auto
      span = high - low
      return whole_number_edges(values) if bins == :auto && span / count < 2 && values.all? { |value| value == value.floor && value.abs < 1e15 }

      Array.new(count + 1) do |index|
        if index.zero?
          low
        elsif index == count
          high
        else
          fraction = index.to_f / count
          span.finite? ? low + (span * fraction) : (low * (1 - fraction)) + (high * fraction)
        end
      end.uniq
    end
    private_class_method :edges

    # Bins that hold one whole number here and two there would show peaks that are not in the data.
    def whole_number_edges(values)
      low, high = values.minmax
      Array.new((high - low).to_i + 2) { |index| low - 0.5 + index }
    end
    private_class_method :whole_number_edges

    def validate_edges(values)
      edges = values.map { |value| Data.number(value) }
      raise ArgumentError, "histogram bin edges must be finite and strictly increasing" unless edges.length >= 2 && edges.none?(&:nil?) && edges.each_cons(2).all? { |left, right| left < right }

      edges
    end
    private_class_method :validate_edges

    def quantile(values, probability)
      sorted = values.sort
      position = (sorted.length - 1) * probability
      low = position.floor
      sorted[low] + ((sorted[position.ceil] - sorted[low]) * (position - low))
    end
  end

  module BoxPlot
    module_function

    # The box spans the middle half of the values. Whiskers end at the last value within
    # 1.5 times the height of the box, and values beyond them are outliers.
    def points(data, values = nil)
      raise ArgumentError, "box needs a hash of value lists, or categories and value lists" unless values || data.is_a?(Hash)
      raise ArgumentError, "categories and value lists must have the same number of entries" if values && Array(data).length != values.length

      (values ? Array(data).zip(values) : data).map do |category, list|
        list = Array(list).filter_map { |value| Data.number(value) }
        next { x: category, y: nil } if list.empty?

        q1, median, q3 = [0.25, 0.5, 0.75].map { |probability| Histogram.quantile(list, probability) }
        reach = 1.5 * (q3 - q1)
        inside, outliers = list.partition { |value| value.between?(q1 - reach, q3 + reach) }
        # Interpolated quartiles can lie beyond the last value inside.
        { x: category, y: median, q1:, q3:, low: [inside.min, q1].min, high: [inside.max, q3].max, outliers: outliers.uniq }
      end
    end
  end

  module Ticks
    module_function

    def linear(minimum, maximum, count: 5, step: nil)
      return [minimum] if minimum >= maximum
      return [minimum, 0.0, maximum] unless (maximum - minimum).finite?

      step ||= linear_step(minimum, maximum, count:)
      first = (minimum / step).ceil * step
      last = (maximum / step).floor * step
      ticks = []
      value = first
      while value <= last + (step * 1e-10) && ticks.length < 1000
        ticks << ((value / step).round(10) * step)
        value += step
      end
      ticks.empty? ? [minimum, maximum].uniq : ticks
    end

    def linear_step(minimum, maximum, count: 5)
      return 1.0 unless maximum > minimum

      span = (maximum - minimum).to_f
      raw = span / [count - 1, 1].max
      raw = span if raw.zero?
      power = 10.0**Math.log10(raw).floor
      return raw if power.zero?

      fraction = raw / power
      (if fraction <= 1
         1
       elsif fraction <= 2
         2
       else
         fraction <= 5 ? 5 : 10
       end) * power
    end

    def log(minimum, maximum)
      low = Math.log10(minimum).floor
      high = Math.log10(maximum).ceil
      multiples = high - low <= 2 ? [1, 2, 5] : [1]
      ticks = (low..high).flat_map { |power| multiples.map { |multiple| multiple * (10.0**power) } }.grep(minimum..maximum)
      ticks.length < 2 ? linear(minimum, maximum) : ticks
    end

    def time(minimum, maximum, offset: 0)
      unit, amount = time_interval(maximum - minimum)
      ticks = if %i[month year].include?(unit)
                calendar_ticks(minimum, maximum, offset, unit, amount)
              else
                time_ticks(minimum, maximum, offset, unit, amount)
              end
      ticks = ticks.select { |tick| tick.to_f >= minimum }
      ticks.empty? ? [zoned_time(minimum, offset), zoned_time(maximum, offset)].uniq : ticks
    end

    def time_interval(span)
      intervals = [
        [:second, 1, 1], [:second, 5, 5], [:second, 15, 15], [:second, 30, 30],
        [:minute, 1, 60], [:minute, 5, 300], [:minute, 15, 900], [:minute, 30, 1800],
        [:hour, 1, 3600], [:hour, 3, 10_800], [:hour, 6, 21_600], [:hour, 12, 43_200],
        [:day, 1, 86_400], [:day, 2, 172_800], [:week, 1, 604_800], [:week, 2, 1_209_600],
        [:month, 1, 2_629_746], [:month, 2, 5_259_492], [:month, 3, 7_889_238], [:month, 6, 15_778_476],
        [:year, 1, 31_556_952], [:year, 2, 63_113_904], [:year, 5, 157_784_760], [:year, 10, 315_569_520]
      ]
      unit, amount, = intervals.min_by { |_, _, seconds| Math.log(seconds / [span / 5.0, 1].max).abs }
      [unit, amount]
    end

    def time_ticks(minimum, maximum, offset, unit, amount)
      seconds = { second: 1, minute: 60, hour: 3600, day: 86_400, week: 604_800 }.fetch(unit) * amount
      anchor = unit == :week ? 345_600 : 0 # 1970-01-05, a Monday.
      zone_offset = offset || Time.at(minimum).localtime.utc_offset
      first = (((minimum + zone_offset - anchor) / seconds).ceil * seconds) + anchor - zone_offset
      values = []
      value = first
      while value <= maximum && values.length < 1000
        values << zoned_time(value, offset)
        value += seconds
      end
      values
    end
    private_class_method :time_ticks

    def calendar_ticks(minimum, maximum, offset, unit, amount)
      first = zoned_time(minimum, offset)
      last = zoned_time(maximum, offset)
      if unit == :month
        month_index = (first.year * 12) + first.month - 1
        month_index = (month_index.to_f / amount).ceil * amount
        values = []
        while month_index <= (last.year * 12) + last.month - 1 && values.length < 1000
          year, month = month_index.divmod(12)
          values << time_at(year, month + 1, 1, offset)
          month_index += amount
        end
      else
        year = ((first.year.to_f / amount).ceil * amount).to_i
        values = []
        while year <= last.year && values.length < 1000
          values << time_at(year, 1, 1, offset)
          year += amount
        end
      end
      values
    end
    private_class_method :calendar_ticks

    def zoned_time(timestamp, offset)
      time = Time.at(timestamp)
      offset.nil? ? time.localtime : time.getlocal(offset)
    end
    private_class_method :zoned_time

    def time_at(year, month, day, offset)
      return Time.local(year, month, day) if offset.nil?

      Time.new(year, month, day, 0, 0, 0, offset)
    end
    private_class_method :time_at

    def number_label(value)
      return value.to_s unless value.finite?
      return format("%.8g", value) if (!value.zero? && value.abs < 1e-6) || value.abs >= 1e15

      value.to_i == value ? value.to_i.to_s : format("%.8f", value).sub(/0+\z/, "").sub(/\.\z/, "")
    end

    def thousands_label(value)
      value.is_a?(Numeric) ? number_label(value).sub(/\d+/) { |digits| digits.gsub(/(?<=\d)(?=(?:\d{3})+\z)/, ",") } : value.to_s
    end

    # Writes 1250000 as 1.25M. A number that rounds up to 1000 of its unit gets the next unit.
    def compact_label(value)
      return value.to_s unless value.is_a?(Numeric)
      return number_label(value) if value.abs < 1000

      power = (1..4).find { |candidate| (value / (1000.0**candidate)).round(3).abs < 1000 } || 4
      "#{number_label((value / (1000.0**power)).round(3))}#{%w[k M B T][power - 1]}"
    end

    def percent_label(value) = value.is_a?(Numeric) ? "#{thousands_label(value * 100)}%" : value.to_s
  end

  module Scales
    class Linear
      attr_reader :domain, :ticks
      attr_accessor :range

      def initialize(values, options = {}, include_zero: false, **axis_options)
        options = options.merge(axis_options)
        values = values.filter_map { |value| Data.number(value) }
        low, high = values.minmax
        low ||= 0.0
        high ||= 1.0
        low = [low, 0.0].min if include_zero
        high = [high, 0.0].max if include_zero
        low = limit(options[:min], low, "minimum")
        high = limit(options[:max], high, "maximum")
        if low == high
          raise ArgumentError, "linear axis minimum must be less than maximum" if options[:min] && options[:max]

          low -= low.zero? ? 1 : low.abs * 0.1 if options[:min].nil?
          high += high.zero? ? 1 : high.abs * 0.1 if options[:max].nil?
        end
        raise ArgumentError, "linear axis minimum must be less than maximum" unless low < high

        if (high - low).finite?
          step = Ticks.linear_step(low, high)
          low = (low / step).floor * step if options[:min].nil?
          high = (high / step).ceil * step if options[:max].nil?
        end
        @ticks = Ticks.linear(low, high, step:)
        @domain = [low, high]
      end

      def map(value)
        value = Data.number(value)
        return nil unless value

        span = @domain[1] - @domain[0]
        fraction = (value - @domain[0]) / span
        unless span.finite?
          numerator = (value / 2.0) - (@domain[0] / 2.0)
          denominator = (@domain[1] / 2.0) - (@domain[0] / 2.0)
          fraction = numerator / denominator
        end
        @range[0] + (fraction * (@range[1] - @range[0]))
      end

      def format(value) = Ticks.number_label(value)

      private

      def limit(value, fallback, name)
        return fallback if value.nil?

        number = Data.number(value)
        raise ArgumentError, "linear axis #{name} must be numeric" unless number

        number
      end
    end

    class Log
      attr_reader :domain, :ticks
      attr_accessor :range

      def initialize(values, options = {})
        positive = values.filter_map { |value| Data.number(value) }.select(&:positive?)
        low, high = positive.minmax
        low ||= 1.0
        high ||= 10.0
        low = axis_limit(options[:min], low, "minimum")
        high = axis_limit(options[:max], high, "maximum")
        raise ArgumentError, "log axis limits must be positive" unless low.positive? && high.positive?
        raise ArgumentError, "log axis minimum must be less than maximum" if low == high && options[:min] && options[:max]

        high = low * 10 if low == high
        raise ArgumentError, "log axis minimum must be less than maximum" unless low < high

        @ticks = Ticks.log(low, high)
        @domain = [low, high]
      end

      def map(value)
        number = Data.number(value)
        return nil unless number&.positive?

        (@range[0] + ((Math.log10(number) - Math.log10(@domain[0])) * (@range[1] - @range[0]) / (Math.log10(@domain[1]) - Math.log10(@domain[0]))))
      end

      def format(value) = Ticks.number_label(value)

      private

      def axis_limit(value, fallback, name)
        return fallback if value.nil?

        number = Data.number(value)
        raise ArgumentError, "log axis #{name} must be finite and positive" unless number&.positive?

        number
      end
    end

    class Band
      attr_reader :domain, :ticks
      attr_accessor :range

      def initialize(values, options = {})
        values = values.compact.uniq
        order = options[:order]
        values = order.select { |value| values.include?(value) } + (values - order) if order
        @domain = @ticks = values
      end

      def map(value)
        index = @domain.index(value)
        return nil unless index

        @range[0] + ((index + 0.5) * (@range[1] - @range[0]) / @domain.length)
      end

      def bandwidth = (@range[1] - @range[0]).abs / [@domain.length, 1].max
      def format(value) = value.to_s
    end

    class Time
      attr_reader :domain, :ticks
      attr_accessor :range

      def initialize(values, options = {})
        values = values.compact.map { |value| moment(value) }
        options = options.merge(options.slice(:min, :max).transform_values { |value| moment(value) })
        raise ArgumentError, "time axis needs Time or Date values" unless values.all? { |value| value.is_a?(::Time) || value.is_a?(Date) }

        times = values.grep(::Time)
        zone_names = times.map(&:zone).uniq
        offsets = values.filter_map { |value| time_offset(value) }.uniq
        @local_time = !times.empty? && values.none?(DateTime) && times.all? { |value| local_time?(value) }
        raise ArgumentError, "time axis values must use the same time zone" if !@local_time && (offsets.length > 1 || zone_names.length > 1)

        @offset = @local_time ? nil : offsets.first || 0
        numbers = values.map { |value| timestamp(value) }
        low, high = numbers.minmax
        raise ArgumentError, "time axis needs at least one date or time value" unless low

        if options[:min]
          validate_bound(options[:min], "minimum")

          low = timestamp(options[:min])
          raise ArgumentError, "time axis minimum must be a Time or Date" unless low
        end
        if options[:max]
          validate_bound(options[:max], "maximum")

          high = timestamp(options[:max])
          raise ArgumentError, "time axis maximum must be a Time or Date" unless high
        end
        if low == high
          raise ArgumentError, "time axis minimum must be less than maximum" if options[:min] && options[:max]

          if options[:min]
            high += 3600
          elsif options[:max]
            low -= 3600
          else
            low -= 1800
            high += 1800
          end
        end
        raise ArgumentError, "time axis minimum must be less than maximum" unless low < high

        @domain = [low, high]
        @tick_unit, = Ticks.time_interval(high - low)
        @ticks = Ticks.time(low, high, offset: @offset)
        @several_days = @ticks.first.to_date != @ticks.last.to_date
      end

      def map(value)
        number = timestamp(moment(value))
        return nil unless number

        @range[0] + ((number - @domain[0]) * (@range[1] - @range[0]) / (@domain[1] - @domain[0]))
      rescue ArgumentError, TypeError
        nil
      end

      def format(value)
        time = if value.is_a?(::Time)
                 @local_time ? value.localtime : value.getlocal(@offset)
               else
                 as_time(value)
               end
        format_string = case @tick_unit
                        when :second then "%H:%M:%S"
                        when :minute, :hour then @several_days && time.hour.zero? && time.min.zero? ? "%Y-%m-%d" : "%H:%M"
                        when :day, :week then "%Y-%m-%d"
                        when :month then "%Y-%m"
                        when :year then "%Y"
                        end
        time.strftime(format_string)
      end

      private

      # Reads the text of a CSV column, such as 2026-11-30, 2026/11/30 14:05, or 2026-11.
      def moment(value)
        return value unless value.is_a?(String)

        _, year, month, day, time = *value.match(%r{\A\s*(\d{4})[-/](\d{1,2})(?:[-/](\d{1,2})([T\s]+\d.*)?)?\s*\z})
        time ? ::Time.parse(value) : Date.new(*[year, month, day || 1].map(&:to_i))
      rescue ArgumentError
        raise ArgumentError, "time axis cannot read #{value.inspect}; write it like 2026-11-30 or 2026-11-30 14:05"
      end

      def time_offset(value)
        return value.utc_offset if value.is_a?(::Time)
        return (value.offset * 86_400).to_i if value.is_a?(DateTime)

        nil
      end

      def local_time?(value)
        ::Time.at(value.to_r).localtime.zone == value.zone
      end

      def validate_bound(value, name)
        raise ArgumentError, "time axis #{name} must be a Time or Date" unless value.is_a?(::Time) || value.is_a?(Date)

        if @local_time
          valid = value.is_a?(::Time) ? local_time?(value) : value.is_a?(Date) && !value.is_a?(DateTime)
          raise ArgumentError, "time axis values must use the same time zone" unless valid
        else
          bound_offset = time_offset(value)
          raise ArgumentError, "time axis values must use the same time zone" if bound_offset && bound_offset != @offset
        end
      end

      def timestamp(value)
        return value.to_f if value.is_a?(::Time)
        return value.to_time.to_f if value.is_a?(DateTime)
        return date_time(value).to_f if value.is_a?(Date)

        nil
      end

      def as_time(value)
        return ::Time.at(value.to_time.to_f).localtime if @local_time && value.is_a?(DateTime)
        return ::Time.at(value.to_time.to_f).getlocal(@offset) if value.is_a?(DateTime)
        return date_time(value) if value.is_a?(Date)

        local_zone = ::Time.at(timestamp(value))
        @local_time ? local_zone.localtime : local_zone.getlocal(@offset)
      end

      def date_time(value)
        return ::Time.local(value.year, value.month, value.day) if @local_time

        ::Time.new(value.year, value.month, value.day, 0, 0, 0, @offset)
      end
    end
  end

  module TextMetrics
    module_function

    def width(text, size = 12)
      if Inkplot.config.font
        font = font_for(size)
        return font.measure(text.to_s)[0]
      end

      text.to_s.each_char.sum { |character| character.bytesize < 3 ? size * 0.58 : size }
    rescue LoadError
      raise if Inkplot.config.font

      text.to_s.length * size * 0.58
    end

    # Shortens text with an ellipsis so that it fits into the given width.
    def fit(text, available, size = 12)
      text = text.to_s
      return text if width(text, size) <= available

      kept = (0...text.length).to_a.reverse.find { |length| width("#{text[0, length].rstrip}...", size) <= available }
      "#{text[0, kept || 0].rstrip}..."
    end

    def font_for(size = 12)
      require "glyphic"
      if Inkplot.config.font
        @fonts ||= {}
        return @fonts[[Inkplot.config.font, size]] ||= Glyphic.load(Inkplot.config.font, size: size, antialias: true)
      end

      Glyphic.default
    rescue LoadError => e
      raise LoadError, "font metrics need glyphic; install it with `gem install glyphic` (#{e.message})"
    end
  end

  module Theme
    PALETTE = %w[#0072B2 #E69F00 #009E73 #D55E00 #CC79A7 #56B4E9 #F0E442 #333333].freeze
    # The CSS color names, each followed by its hex code.
    NAMED_COLORS = <<~COLORS.split.each_slice(2).to_h { |name, hex| [name, "##{hex}"] }.freeze
      aliceblue F0F8FF antiquewhite FAEBD7 aqua 00FFFF aquamarine 7FFFD4 azure F0FFFF beige F5F5DC bisque FFE4C4 black 000000
      blanchedalmond FFEBCD blue 0000FF blueviolet 8A2BE2 brown A52A2A burlywood DEB887 cadetblue 5F9EA0 chartreuse 7FFF00
      chocolate D2691E coral FF7F50 cornflowerblue 6495ED cornsilk FFF8DC crimson DC143C cyan 00FFFF darkblue 00008B darkcyan 008B8B
      darkgoldenrod B8860B darkgray A9A9A9 darkgreen 006400 darkgrey A9A9A9 darkkhaki BDB76B darkmagenta 8B008B darkolivegreen 556B2F
      darkorange FF8C00 darkorchid 9932CC darkred 8B0000 darksalmon E9967A darkseagreen 8FBC8F darkslateblue 483D8B darkslategray 2F4F4F
      darkslategrey 2F4F4F darkturquoise 00CED1 darkviolet 9400D3 deeppink FF1493 deepskyblue 00BFFF dimgray 696969 dimgrey 696969
      dodgerblue 1E90FF firebrick B22222 floralwhite FFFAF0 forestgreen 228B22 fuchsia FF00FF gainsboro DCDCDC ghostwhite F8F8FF
      gold FFD700 goldenrod DAA520 gray 808080 green 008000 greenyellow ADFF2F grey 808080 honeydew F0FFF0 hotpink FF69B4
      indianred CD5C5C indigo 4B0082 ivory FFFFF0 khaki F0E68C lavender E6E6FA lavenderblush FFF0F5 lawngreen 7CFC00 lemonchiffon FFFACD
      lightblue ADD8E6 lightcoral F08080 lightcyan E0FFFF lightgoldenrodyellow FAFAD2 lightgray D3D3D3 lightgreen 90EE90
      lightgrey D3D3D3 lightpink FFB6C1 lightsalmon FFA07A lightseagreen 20B2AA lightskyblue 87CEFA lightslategray 778899
      lightslategrey 778899 lightsteelblue B0C4DE lightyellow FFFFE0 lime 00FF00 limegreen 32CD32 linen FAF0E6 magenta FF00FF
      maroon 800000 mediumaquamarine 66CDAA mediumblue 0000CD mediumorchid BA55D3 mediumpurple 9370DB mediumseagreen 3CB371
      mediumslateblue 7B68EE mediumspringgreen 00FA9A mediumturquoise 48D1CC mediumvioletred C71585 midnightblue 191970 mintcream F5FFFA
      mistyrose FFE4E1 moccasin FFE4B5 navajowhite FFDEAD navy 000080 oldlace FDF5E6 olive 808000 olivedrab 6B8E23 orange FFA500
      orangered FF4500 orchid DA70D6 palegoldenrod EEE8AA palegreen 98FB98 paleturquoise AFEEEE palevioletred DB7093 papayawhip FFEFD5
      peachpuff FFDAB9 peru CD853F pink FFC0CB plum DDA0DD powderblue B0E0E6 purple 800080 rebeccapurple 663399 red FF0000
      rosybrown BC8F8F royalblue 4169E1 saddlebrown 8B4513 salmon FA8072 sandybrown F4A460 seagreen 2E8B57 seashell FFF5EE sienna A0522D
      silver C0C0C0 skyblue 87CEEB slateblue 6A5ACD slategray 708090 slategrey 708090 snow FFFAFA springgreen 00FF7F steelblue 4682B4
      tan D2B48C teal 008080 thistle D8BFD8 tomato FF6347 transparent 00000000 turquoise 40E0D0 violet EE82EE wheat F5DEB3 white FFFFFF
      whitesmoke F5F5F5 yellow FFFF00 yellowgreen 9ACD32
    COLORS
    VALUES = {
      light: { background: "#FFFFFF", foreground: "#20242B", grid: "#E7EAF0", axis: "#626B78" },
      dark: { background: "#171B22", foreground: "#E8ECF2", grid: "#303744", axis: "#A9B2C0" }
    }.freeze

    module_function

    def colors(name)
      VALUES.fetch(name.to_sym) { raise ArgumentError, "theme must be :light or :dark" }
    end

    # The color of text that is easy to read on a color.
    def text_on(color)
      red, green, blue = Renderers::PNG.send(:color, color)
      (0.299 * red) + (0.587 * green) + (0.114 * blue) > 140 ? "#20242B" : "#FFFFFF"
    end

    def series_color(index, theme)
      color = PALETTE[index % PALETTE.length]
      return color if index < PALETTE.length || theme.to_sym == :light

      rgb = color.delete_prefix("#").scan(/../).map { |part| part.to_i(16) }
      rgb.map { |channel| ((channel * 0.72) + (255 * 0.28)).round }.map { |channel| format("%02X", channel) }.join.prepend("#")
    end

    def validate_color(color)
      return nil if color.nil?

      return color.map { |channel| format("%02X", channel) }.join.prepend("#") if channels?(color)

      value = color.to_s
      return value if value.match?(/\A(?:#[\da-fA-F]{3,4}|#[\da-fA-F]{6}|#[\da-fA-F]{8})\z/) || NAMED_COLORS.key?(value.downcase)

      raise ArgumentError, "color must be a CSS color name, a hexadecimal value, or [red, green, blue] from 0 to 255, got #{color.inspect}"
    end

    def channels?(color)
      color.is_a?(Array) && color.length.between?(3, 4) && color.all? { |channel| channel.is_a?(Integer) && channel.between?(0, 255) }
    end
  end

  class Builder
    LINE_OPTIONS = %i[dash gaps cap join width points].freeze
    MARK_OPTIONS = { line: LINE_OPTIONS, step: LINE_OPTIONS, scatter: %i[radius opacity trend], area: %i[stacked], band: [], bar: %i[horizontal stacked show_values],
                     box: %i[horizontal], heatmap: %i[format], histogram: [] }.transform_values { |names| [*names, :axis].freeze }.freeze
    private_constant :LINE_OPTIONS, :MARK_OPTIONS

    attr_reader :width, :height, :theme, :series, :x_options, :y_options, :y2_options, :notes
    attr_accessor :title_text, :x_label_text, :y_label_text, :y2_label_text, :legend_options

    def initialize(width: 640, height: 360, theme: :light, title: nil, x_label: nil, y_label: nil)
      @width = Integer(width)
      @height = Integer(height)
      raise ArgumentError, "chart dimensions must be at least 120×100" if @width < 120 || @height < 100

      @theme = theme.to_sym
      Theme.colors(@theme)
      @title_text = title
      @x_label_text = x_label
      @y_label_text = y_label
      @x_options = {}
      @y_options = {}
      @y2_options = {}
      @legend_options = { position: :top_right }
      @series = []
      @notes = []
    end

    def title(value) = @title_text = value.to_s

    def x_axis(label: nil, type: nil, scale: nil, min: nil, max: nil, order: nil, format: nil, reverse: false)
      format = formatter(format)
      @x_label_text = label.to_s if label
      @x_options = { type:, scale:, min:, max:, order:, format:, reverse: reverse || nil }.compact
    end

    def y_axis(label: nil, type: nil, scale: nil, min: nil, max: nil, order: nil, format: nil, reverse: false)
      format = formatter(format)
      @y_label_text = label.to_s if label
      @y_options = { type:, scale:, min:, max:, order:, format:, reverse: reverse || nil }.compact
    end

    # The axis on the right, for marks with `axis: :y2`.
    def y2_axis(label: nil, type: nil, scale: nil, min: nil, max: nil, order: nil, format: nil, reverse: false)
      format = formatter(format)
      @y2_label_text = label.to_s if label
      @y2_options = { type:, scale:, min:, max:, order:, format:, reverse: reverse || nil }.compact
    end

    def legend(position: :top_right) = @legend_options = { position: position.to_sym }

    def line(data, values = nil, x: nil, y: nil, label: nil, color: nil, dash: false, gaps: :break, cap: :butt, join: :miter, error: nil, **)
      add(:line, points(data, values, x:, y:, error:), label:, color:, dash:, gaps:, cap:, join:, **)
    end

    def scatter(data, values = nil, x: nil, y: nil, label: nil, color: nil, size: nil, radius: 4, opacity: 1, trend: false, error: nil, **)
      add(:scatter, points(data, values, x:, y:, size:, error:), label:, color:, radius:, opacity:, trend:, **)
    end

    def area(data, values = nil, x: nil, y: nil, label: nil, color: nil, stacked: false, **)
      add(:area, Data.points(data, values, x:, y:), label:, color:, stacked:, **)
    end

    # Fills the space between two values at each position, such as the uncertainty around a line.
    def band(data, lows = nil, highs = nil, x: nil, low: nil, high: nil, label: nil, color: nil, **)
      raise ArgumentError, "a band needs its low and high values, as arrays or as the record keys low: and high:" unless (lows && highs) || (low && high)

      edges = lows ? [lows, highs].map { |values| Data.points(data, values) } : [low, high].map { |key| Data.points(data, x:, y: key) }
      points = edges.transpose.map do |pair|
        ends = pair.map { |point| point[:y] }
        ends.all? ? { x: pair.first[:x], low: ends.min, high: ends.max } : { x: pair.first[:x] }
      end
      add(:band, points, label:, color:, **)
    end

    def step(data, values = nil, x: nil, y: nil, label: nil, color: nil, **)
      add(:step, Data.points(data, values, x:, y:), label:, color:, **)
    end

    def bar(data, values = nil, x: nil, y: nil, label: nil, color: nil, horizontal: false, stacked: false, error: nil, **)
      add(:bar, points(data, values, x:, y:, error:), label:, color:, horizontal:, stacked:, **)
    end

    def box(categories, values = nil, label: nil, color: nil, horizontal: false, axis: :y)
      add(:box, BoxPlot.points(categories, values), label:, color:, horizontal:, axis:)
    end

    def heatmap(data, x: nil, y: nil, value: nil, color: nil, format: nil)
      format = formatter(format)
      add(:heatmap, Heatmap.points(data, x:, y:, value:), color:, format:)
    end

    def histogram(values, bins: :auto, label: nil, color: nil, axis: :y)
      add(:histogram, Histogram.points(values, bins), label:, color:, axis:)
    end

    def hline(value, label: nil, color: nil, dash: true)
      number = Data.number(value)
      raise ArgumentError, "horizontal rule value must be finite and numeric" unless number

      @notes << { type: :hline, value: number, label:, color: Theme.validate_color(color), dash: }
    end

    def vline(value, label: nil, color: nil, dash: true)
      @notes << { type: :vline, value:, label:, color: Theme.validate_color(color), dash: }
    end

    # Colors the part of the plot between two values of the y axis, or from one value on, as in hspan(95..).
    def hspan(range, label: nil, color: nil)
      range = span(range)
      ends = [range.begin, range.end].map { |value| value && (Data.number(value) || raise(ArgumentError, "the ends of hspan must be finite and numeric")) }
      @notes << { type: :hspan, ends:, label:, color: Theme.validate_color(color) }
    end

    # Colors the part of the plot between two positions of the x axis, such as two dates or categories.
    def vspan(range, label: nil, color: nil)
      range = span(range)
      @notes << { type: :vspan, ends: [range.begin, range.end], label:, color: Theme.validate_color(color) }
    end

    def span(range)
      return range if range.is_a?(Range) && (range.begin || range.end)

      raise ArgumentError, "a span needs a range with at least one end, such as 40..60 or 95.."
    end
    private :span

    def annotate(x, y, text, color: nil, anchor: :start)
      raise ArgumentError, "annotation text must not be empty" if text.to_s.empty?
      raise ArgumentError, "annotation anchor must be :start, :middle, or :end" unless %i[start middle end].include?(anchor.to_sym)

      @notes << { type: :text, x:, y:, text: text.to_s, color: Theme.validate_color(color), anchor: anchor.to_sym }
    end

    def add(type, points, label: nil, color: nil, **options)
      type = type.to_sym
      raise ArgumentError, "unsupported chart mark: #{type}; use #{MARK_OPTIONS.keys.join(", ")}" unless MARK_OPTIONS.key?(type)
      raise ArgumentError, "a heatmap cannot share its chart with other marks" if @series.any? { |item| item.type == :heatmap } || (type == :heatmap && @series.any?)
      raise ArgumentError, "error bars need a line, scatter, or bar mark" if options[:error]

      unknown = options.keys - MARK_OPTIONS.fetch(type)
      raise ArgumentError, "#{type} has no option #{unknown.map(&:inspect).join(", ")}; it takes label, color, #{MARK_OPTIONS.fetch(type).join(", ")}" if unknown.any?
      raise ArgumentError, "stacked must be true, false, or :percent" if options[:stacked].is_a?(Symbol) && options[:stacked] != :percent
      raise ArgumentError, "error bars cannot be drawn on stacked bars" if options[:stacked] && points.any? { |point| point[:low] }

      options[:axis] = (options[:axis] || :y).to_sym
      raise ArgumentError, "axis must be :y or :y2" unless %i[y y2].include?(options[:axis])
      raise ArgumentError, "horizontal marks cannot use axis: :y2" if options[:axis] == :y2 && options[:horizontal]

      raise ArgumentError, "gaps must be :break or :connect" if options[:gaps] && !%i[break connect].include?(options[:gaps])

      if type == :line
        options[:cap] = (options[:cap] || :butt).to_sym
        options[:join] = (options[:join] || :miter).to_sym
        raise ArgumentError, "line cap must be :butt or :round" unless %i[butt round].include?(options[:cap])
        raise ArgumentError, "line join must be :miter, :round, or :bevel" unless %i[miter round bevel].include?(options[:join])

        options[:width] = Data.number(options[:width] || 2)
        raise ArgumentError, "line width must be finite and positive" unless options[:width]&.positive?
      end

      if type == :scatter
        options[:radius] = Data.number(options[:radius] || 4)
        raise ArgumentError, "point radius must be finite and positive" unless options[:radius]&.positive?

        options[:opacity] = Data.number(options[:opacity] || 1)
        raise ArgumentError, "point opacity must be above 0 and at most 1" unless options[:opacity]&.positive? && options[:opacity] <= 1
      end

      @series << Series.new(type:, points:, label: label&.to_s, color: Theme.validate_color(color), options:)
      self
    end

    private

    def points(data, values, error:, **)
      result = Data.points(data, values, **)
      error ? Data.with_errors(result, data, error) : result
    end

    def formatter(format)
      return format if format.nil? || format.respond_to?(:call)
      return Ticks.method(:"#{format}_label") if %i[thousands percent compact].include?(format)

      raise ArgumentError, "format must be :thousands, :percent, :compact, or respond to call"
    end
  end

  class Chart
    attr_reader :builder

    def initialize(builder)
      @builder = builder
    end

    def width = builder.width
    def height = builder.height

    # The default output would hold all data.
    def inspect = "#<#{self.class} #{width}x#{height}>"

    def to_svg(width: self.width, height: self.height)
      Renderers::SVG.render(scene(width:, height:))
    end

    def to_image(width: self.width, height: self.height, scale: 1)
      Renderers::PNG.render(scene(width:, height:), scale:)
    end

    def to_png(width: self.width, height: self.height, scale: 1)
      Renderers::PNG.encode(to_image(width:, height:, scale:))
    end

    def _repr_svg_ = to_svg

    def to_inlay
      { svg: to_svg, png: -> { to_png } }
    end

    def save(path, width: self.width, height: self.height, scale: 1)
      case File.extname(String(path)).downcase
      when ".svg" then File.write(path, to_svg(width:, height:))
      when ".png" then File.binwrite(path, to_png(width:, height:, scale:))
      else raise ArgumentError, "output path must end in .svg or .png"
      end
      path
    end

    # What the renderers and Grid draw.
    def scene(width:, height:, together: [self]) = SceneBuilder.call(self, width:, height:, together:)

    private

    def series = builder.series
  end

  # Several charts on one page. A column is as wide as its widest chart, and a row as high as its highest one.
  class Grid < Chart
    TITLE_HEIGHT = 36
    private_constant :TITLE_HEIGHT

    def initialize(charts, columns: 2, title: nil, shared: false)
      raise ArgumentError, "grid needs an array of charts" unless charts.is_a?(Array) && charts.any? && charts.all? { |chart| chart.is_a?(Chart) && !chart.is_a?(Grid) }
      raise ArgumentError, "columns must be a positive Integer" unless columns.is_a?(Integer) && columns.positive?

      super(charts.first.builder)
      raise ArgumentError, "shared axes need charts with marks, all upright or all horizontal" if shared && (charts.any?(Pie) || charts.map { |chart| SceneBuilder.horizontal?(chart.builder.series) }.uniq.length > 1)

      @rows = charts.each_slice(columns).to_a
      @title = title
      @together = shared ? { together: charts } : {}
    end

    def width = column_widths.sum
    def height = title_height + row_heights.sum

    def to_svg(width: self.width, height: self.height)
      Renderers::SVG.render_page(Integer(width), Integer(height), parts(width, height), background: colors[:background])
    end

    def to_image(width: self.width, height: self.height, scale: 1)
      Renderers::PNG.render_page(Integer(width), Integer(height), parts(width, height), background: colors[:background], scale:)
    end

    private

    def colors = Theme.colors(builder.theme)
    def title_height = @title ? TITLE_HEIGHT : 0
    def row_heights = @rows.map { |row| row.map(&:height).max }
    def column_widths = Array.new(@rows.first.length) { |index| @rows.filter_map { |row| row[index]&.width }.max }

    # The scenes with their positions.
    def parts(width, height)
      lefts = edges(column_widths, Integer(width))
      tops = edges(row_heights, Integer(height) - title_height)
      scenes = @rows.zip(tops.each_cons(2)).flat_map do |row, (top, bottom)|
        row.zip(lefts.each_cons(2)).map { |chart, (left, right)| [chart.scene(width: right - left, height: bottom - top, **@together), left, title_height + top] }
      end
      @title ? [[title_scene(Integer(width)), 0, 0], *scenes] : scenes
    end

    # The borders between the cells when they fill the given length.
    def edges(sizes, length)
      sizes.each_with_object([0]) { |size, sums| sums << (sums.last + size) }.map { |sum| sum * length / sizes.sum }
    end

    def title_scene(width)
      elements = [{ type: :rect, x: 0, y: 0, width:, height: TITLE_HEIGHT, fill: colors[:background] },
                  { type: :text, x: width / 2.0, y: 26, text: TextMetrics.fit(@title, width - 40, 18), fill: colors[:foreground], anchor: :middle, size: 18 }]
      Scene.new(width:, height: TITLE_HEIGHT, background: colors[:background], clip: [0, 0, width, TITLE_HEIGHT], marks: [], elements:)
    end
  end

  # The text that a browser shows while the pointer rests on a mark. It has the plain values, because the format of an
  # axis can be made for its ticks only.
  module Tooltip
    module_function

    def value(value)
      case value
      when Float, Integer then Ticks.number_label(value)
      when ::Time then value.strftime("%Y-%m-%d %H:%M:%S").delete_suffix(" 00:00:00")
      else value.to_s
      end
    end

    def point(point, label, separator: ": ")
      text = [point[:x], point[:whole] || point[:y]].map { |number| value(number) }.join(separator)
      text += " (#{share(point[:y])})" if point[:whole] && point[:y]
      [label, text].compact.join("\n")
    end

    def share(value) = value.positive? && value < 0.005 ? "<1%" : "#{(value * 100).round}%"

    # Bin edges are rounded to a hundredth of the bin.
    def bin(point, label)
      width = point[:x1] - point[:x0]
      digits = width.finite? ? 2 - Math.log10(width).floor : 0
      edges = point.values_at(:x0, :x1).map { |edge| value(edge.round(digits)) }
      [label, "#{edges.join(" to ")}: #{point[:y]}"].compact.join("\n")
    end

    def box(point, label)
      low, q1, median, q3, high = point.values_at(:low, :q1, :y, :q3, :high).map { |number| value(number) }
      [label, value(point[:x]), "median #{median}", "box #{q1} to #{q3}", "whiskers #{low} to #{high}"].compact.join("\n")
    end
  end

  # Colors the cells of a heatmap from a tint of the background to the full color.
  class HeatScale
    KEY_STEPS = 32

    # The colors suit all values, which other charts can have too.
    def initialize(series, theme, values)
      @cells = series.points.select { |point| point[:value] }
      @background = rgb(Theme.colors(theme)[:background])
      @color = rgb(series.color || Theme.series_color(0, theme))
      @low, @high = values.minmax
      @format = series.options[:format] || Ticks.method(:number_label)
    end

    def key_width = labels.map { |label| TextMetrics.width(label, 10) }.max.ceil + 36

    def key((_left, top, right, bottom), text_color)
      step = (bottom - top) / KEY_STEPS.to_f
      colors = @low == @high ? [1.0] * KEY_STEPS : Array.new(KEY_STEPS) { |index| index / (KEY_STEPS - 1.0) }
      # Every step reaches down to the bottom, below the steps that follow, so no seam shows.
      steps = colors.each_with_index.reverse_each.map do |fraction, index|
        { type: :rect, class: "heatmap-key", x: right + 12, y: bottom - ((index + 1) * step), width: 10, height: (index + 1) * step, fill: hex(blend(fraction)) }
      end
      steps + [bottom, top + 9].zip(labels).map { |y, text| { type: :text, x: right + 27, y:, text:, fill: text_color, anchor: :start, size: 10 } }
    end

    def cells(x_scale, y_scale)
      width = x_scale.bandwidth
      height = y_scale.bandwidth
      texts = @cells.map { |point| @format.call(point[:value]).to_s }
      fits = height >= 14 && texts.all? { |text| TextMetrics.width(text, 11) <= width - 4 }
      gap = [width, height].min > 4 ? 1 : 0
      @cells.zip(texts).flat_map do |point, text|
        x = x_scale.map(point[:x])
        y = y_scale.map(point[:y])
        fill = blend(@low == @high ? 1.0 : (point[:value] - @low) / (@high - @low))
        title = "#{Tooltip.value(point[:y])}, #{Tooltip.value(point[:x])}: #{text}"
        cell = { type: :rect, class: "heatmap-cell", series_index: 0, x: x - (width / 2), y: y - (height / 2), width: width - gap, height: height - gap, fill: hex(fill), title: }
        fits ? [cell, { type: :text, series_index: 0, x:, y: y + 4, text:, fill: Theme.text_on(hex(fill)), anchor: :middle, size: 11, title: }] : [cell]
      end
    end

    private

    def labels = [@low, @high].map { |value| @format.call(value).to_s }

    def rgb(color) = Renderers::PNG.send(:color, color).first(3)

    def hex(channels) = "##{channels.pack("C3").unpack1("H*").upcase}"

    def blend(fraction)
      share = 0.08 + (0.92 * fraction)
      @background.zip(@color).map { |from, to| (from + ((to - from) * share)).round }
    end
  end

  module SceneBuilder
    # Any other position puts the legend beside the plot.
    LEGENDS_OVER_PLOT = %i[top_left top bottom_left bottom].freeze
    private_constant :LEGENDS_OVER_PLOT

    module_function

    # The axes suit all charts in `together`.
    def call(chart, width:, height:, together: [chart])
      builder = chart.builder
      width = Integer(width)
      height = Integer(height)
      raise ArgumentError, "chart dimensions must be at least 120×100" if width < 120 || height < 100

      series = with_shares(builder.series)
      raise ArgumentError, "chart has no data marks" if series.empty?

      warn "Inkplot cycles its eight-color palette after eight series." if series.length > Theme::PALETTE.length
      bars = series.select { |item| item.type == :bar && !item.options[:stacked] }
      covered = bars.filter_map { |item| item.points.filter_map { |point| point[:x] if point[:y] }.tally.find { |_, count| count > 1 }&.first }.first
      warn "Inkplot draws several bars on top of each other at #{covered}; add up their values, or use stacked: true." if covered
      colors = Theme.colors(builder.theme)
      right_series, left_series = series.partition { |item| item.options[:axis] == :y2 }
      validate_axes(builder, left_series, right_series)
      horizontal = horizontal?(series)
      heatmap = series.first if series.first.type == :heatmap
      all_series = together == [chart] ? [series] : together.map { |other| with_shares(other.builder.series) }
      x_values, y_values = together.zip(all_series).map { |other, items| axis_values(other.builder, items) }.transpose.map(&:flatten)
      axis_series = all_series.flatten
      x_options = horizontal ? percent_axis(builder.x_options, series) : builder.x_options
      y_options = horizontal ? builder.y_options : percent_axis(builder.y_options, left_series)
      y2_options = percent_axis(builder.y2_options, right_series)
      if horizontal
        x_values.concat(all_series.flat_map { |items| value_label_room(items, x_options, width - 140) })
      else
        y_values.concat(all_series.flat_map { |items| value_label_room(items.reject { |item| item.options[:axis] == :y2 }, y_options, height - 90) })
      end
      x_scale = build_scale(x_values, x_options, :x, axis_series)
      y_scale = build_scale(y_values, y_options, :y, axis_series.reject { |item| item.options[:axis] == :y2 })
      if right_series.any?
        y2_values = plotted_values(right_series) + stacked_totals(right_series) + value_label_room(right_series, y2_options, height - 90)
        y2_scale = build_scale(y2_values, y2_options, :y, right_series)
      end
      x_label = x_options[:format] || x_scale.method(:format)
      y_label = y_options[:format] || y_scale.method(:format)
      x_ticks = ticks(x_scale)
      y_ticks = ticks(y_scale)
      left = (y_ticks.map { |tick| TextMetrics.width(y_label.call(tick), 11) }.max.to_f.ceil + 14).clamp(42, [120, (width * 0.4).floor].max)
      y_label_width = left - 14
      bottom = 34
      bottom += 20 if builder.x_label_text
      left += 18 if builder.y_label_text
      top = builder.title_text ? 40 : 18
      series_colors = series_colors(series, builder.theme)
      legend_items = series.each_with_index.filter_map { |item, index| [item.label, series_colors[index], item.type] if item.label }
      legend_items.uniq!(&:first)
      legend_width = legend_items.map { |label, *| TextMetrics.width(label, 11) }.max.to_f.ceil + 30
      show_legend = legend_items.length > 1 || (legend_items.length == 1 && builder.legend_options[:show_single])
      legend_beside = show_legend && !LEGENDS_OVER_PLOT.include?(builder.legend_options[:position])
      right = legend_beside ? legend_width + 18 : 18
      if y2_scale
        y2_label = y2_options[:format] || y2_scale.method(:format)
        y2_ticks = ticks(y2_scale).map { |tick| [tick, TextMetrics.fit(y2_label.call(tick), [106, (width * 0.4).floor].max, 11)] }
        y2_room = y2_ticks.map { |_, text| TextMetrics.width(text, 11) }.max.to_f.ceil + (builder.y2_label_text ? 32 : 14)
        right = legend_beside ? right + y2_room : [right, y2_room].max
      end
      heat = HeatScale.new(heatmap, builder.theme, axis_series.flat_map { |item| item.points.filter_map { |point| point[:value] } }) if heatmap
      right = heat.key_width if heat
      band = x_scale.is_a?(Scales::Band)
      right = [right, last_label_room(x_scale, x_label, width - left, x_options)].max unless band
      plot_width = width - right - left
      # Ticks can be closer together than an even share of the axis, which can go on after the last one.
      x_scale.range = [0.0, 1.0]
      gap = x_ticks.map { |tick| x_scale.map(tick) }.each_cons(2).map { |one, other| (other - one).abs }.min || 1.0
      tick_gap = [plot_width * gap, 1].max
      longest_tick = x_ticks.map { |tick| TextMetrics.width(x_label.call(tick), 10) }.max.to_f
      rotate_ticks = height >= 180 && longest_tick + 4 > tick_gap
      x_label_width = rotate_ticks ? [longest_tick, height * 0.5].min : longest_tick
      if rotate_ticks
        reach = (x_label_width * Math.sqrt(0.5)).ceil
        bottom += reach
        # Rotated labels lean to the left, so the first one needs room there.
        inset = band ? gap / 2 : 0
        left = ((reach + 12 - ((width - right) * inset)) / (1 - inset)).ceil.clamp(left, [left, 130].max)
        plot_width = width - right - left
        tick_gap = [plot_width * gap, 1].max
      end
      # A label at 45 degrees needs only its line height along the axis.
      tick_stride = ((rotate_ticks ? 14 : longest_tick + 4) / tick_gap).ceil.clamp(1, [x_ticks.length, 1].max)
      shown_ticks = x_ticks.each_index.select { |index| (index % tick_stride).zero? }
      raise ArgumentError, "chart dimensions are too small for labels or legend" if plot_width <= 0 || height - top - bottom <= 0

      x_scale.range = axis_range([left, width - right], x_options)
      y_scale.range = axis_range([height - bottom, top], y_options)
      y2_scale&.range = axis_range([height - bottom, top], y2_options)
      clip = [left, top, width - right, height - bottom]
      marks = []
      elements = [{ type: :rect, x: 0, y: 0, width:, height:, fill: colors[:background] }]

      y_ticks.each do |tick|
        y = y_scale.map(tick)
        next unless y

        elements << { type: :line, class: "grid-line", points: [[left, y], [width - right, y]], stroke: colors[:grid], width: 1 } unless heatmap
        elements << { type: :text, x: left - 8, y: y + 4, text: TextMetrics.fit(y_label.call(tick), y_label_width, 11), fill: colors[:axis], anchor: :end, size: 11 }
      end
      x_ticks.each_with_index do |tick, index|
        next unless shown_ticks.include?(index)

        x = x_scale.map(tick)
        next unless x

        room = rotate_ticks ? [x_label_width, (x - 11) * Math.sqrt(2)].min : x_label_width
        label = TextMetrics.fit(x_label.call(tick), room, 10)
        elements << { type: :line, class: "grid-line", points: [[x, top], [x, height - bottom]], stroke: colors[:grid], width: 1 } if band && !heatmap
        elements << { type: :text, x:, y: height - bottom + 18, text: label, fill: colors[:axis], anchor: rotate_ticks ? :end : :middle, size: 10,
                      rotate: rotate_ticks ? -45 : nil }
      end
      elements << { type: :line, class: "axis-line", points: [[left, top], [left, height - bottom], [width - right, height - bottom]], stroke: colors[:axis], width: 1 }
      elements.concat(right_axis(y2_scale, y2_ticks, clip, colors[:axis])) if y2_scale
      elements << { type: :text, x: width / 2.0, y: 22, text: TextMetrics.fit(builder.title_text, width - 40, 15), fill: colors[:foreground], anchor: :middle, size: 15 } if builder.title_text
      if builder.x_label_text
        center = (left + width - right) / 2.0
        elements << { type: :text, x: center, y: height - 5, text: TextMetrics.fit(builder.x_label_text, ([center, width - center].min * 2) - 8, 11), fill: colors[:foreground], anchor: :middle,
                      size: 11 }
      end
      elements << { type: :text, x: 14, y: height / 2.0, text: TextMetrics.fit(builder.y_label_text, height - 8, 11), fill: colors[:foreground], anchor: :middle, size: 11, rotate: -90 } if builder.y_label_text
      if builder.y2_label_text
        elements << { type: :text, x: width - right + y2_room - 4, y: height / 2.0, text: TextMetrics.fit(builder.y2_label_text, height - 8, 11), fill: colors[:foreground], anchor: :middle,
                      size: 11, rotate: -90 }
      end

      if heat
        elements.concat(heat.key(clip, colors[:axis]))
        marks.concat(heat.cells(x_scale, y_scale))
      end

      bars = series.select { |item| banded?(item) }
      bar_index = 0
      y_scales = { y: y_scale, y2: y2_scale }
      value_formats = { y: horizontal ? x_options : y_options, y2: y2_options }.transform_values { |options| value_format(options) }
      area_layers = stacked_layers(series, x_scale)
      positive_stack = Hash.new(0.0)
      negative_stack = Hash.new(0.0)
      series.each_with_index do |item, index; y_scale|
        y_scale = y_scales.fetch(item.options[:axis])
        color = series_colors[index]
        points = item.points
        if item.type == :band
          edges = points.map { |point| [x_scale.map(point[:x]), *point.values_at(:low, :high).map { |value| value && y_scale.map(value) }] }
          drawable_segments(edges.map { |edge| edge if edge.all? }, false).each do |segment|
            lower, upper = [1, 2].map { |side| segment.map { |edge| [edge[0], edge[side]] } }
            common = { series_index: index, points: upper + lower.reverse, title: item.label }
            marks << if segment.one?
                       { type: :line, class: "lone-band", stroke: color, width: 2, **common }
                     else
                       { type: :polygon, class: "mark-band", fill: color, opacity: 0.22, **common }
                     end
          end
          next
        end
        if item.type == :histogram
          points.each do |point|
            x0 = x_scale.map(point[:x0])
            x1 = x_scale.map(point[:x1])
            y0 = baseline(y_scale, 0)
            y1 = y_scale.map(point[:y])
            next unless x0 && x1 && y0 && y1

            x0, x1 = [x0, x1].minmax
            marks << { type: :rect, class: "histogram-mark", series_index: index, x: x0, y: [y0, y1].min, width: x1 - x0,
                       height: (y0 - y1).abs, fill: color, title: Tooltip.bin(point, item.label) }
          end
          next
        end
        if banded?(item)
          current_bar_index = bar_index
          bar_index += 1
          total = [bars.length, 1].max
        end
        if item.type == :box
          category_scale, value_scale = item.options[:horizontal] ? [y_scale, x_scale] : [x_scale, y_scale]
          slot = category_scale.bandwidth * 0.82 / total
          points.each do |point|
            next unless point[:y] && point[:x]

            center = category_scale.map(point[:x]) + ((current_bar_index - ((total - 1) / 2.0)) * slot)
            marks.concat(box_marks(point, center, [slot * 0.7, 72].min, value_scale, item.options[:horizontal], color:, series_index: index, background: colors[:background], label: item.label))
          end
          next
        end
        if item.type == :bar
          bar_values = item.options[:show_values] ? points.map { |point| value_formats.fetch(item.options[:axis]).call(point[:y]).to_s if point[:y] } : []
          unless item.options[:stacked]
            share = total == 1 ? 1 : 0.82 / total
            fits = if item.options[:horizontal]
                     y_scale.bandwidth * (total == 1 ? 1 : 0.72 / total) >= 11
                   else
                     bar_values.compact.all? { |text| TextMetrics.width(text, 11) <= x_scale.bandwidth * share }
                   end
            bar_values = [] unless fits
          end
          points.zip(bar_values) do |point, text|
            next unless point[:y] && point[:x]

            label = nil

            if item.options[:horizontal]
              band = y_scale.bandwidth * (item.options[:stacked] ? 0.72 : 0.72 / total)
              value = point[:y]
              base = if item.options[:stacked]
                       (value.negative? ? negative_stack : positive_stack)[point[:x]]
                     else
                       0
                     end
              finish = base + value
              if item.options[:stacked]
                (value.negative? ? negative_stack : positive_stack)[point[:x]] = finish
              end
              value = x_scale.map(finish)
              zero = baseline(x_scale, base)
              next unless value && zero

              category_y = y_scale.map(point[:x])
              offset = item.options[:stacked] ? 0 : (current_bar_index - ((total - 1) / 2.0)) * band
              marks << { type: :rect, class: "bar-mark", series_index: index, x: [value, zero].min, y: category_y - (band / 2) + offset, width: (value - zero).abs, height: band,
                         fill: color, title: Tooltip.point(point, item.label) }
              label = bar_value(marks.last, point, text, item.options[:stacked], x_scale, clip, colors[:foreground], horizontal: true) if text
              marks.concat(error_bar(point, category_y + offset, (band / 4).clamp(2, 6), x_scale, true, color: colors[:foreground], series_index: index))
            else
              band = x_scale.bandwidth * (item.options[:stacked] ? 0.78 : 0.82 / total)
              x = x_scale.map(point[:x])
              value = point[:y]
              stack = value.negative? ? negative_stack : positive_stack
              base = item.options[:stacked] ? stack[point[:x]] : 0
              stack[point[:x]] = base + value if item.options[:stacked]
              y0 = baseline(y_scale, base)
              y1 = y_scale.map(base + value)
              next unless y1

              offset = item.options[:stacked] ? 0 : (current_bar_index - ((total - 1) / 2.0)) * band
              marks << { type: :rect, class: "bar-mark", series_index: index, x: x - (band / 2) + offset, y: [y0, y1].min, width: [band - 1, 1].max, height: (y0 - y1).abs,
                         fill: color, title: Tooltip.point(point, item.label) }
              label = bar_value(marks.last, point, text, item.options[:stacked], y_scale, clip, colors[:foreground], horizontal: false) if text
              marks.concat(error_bar(point, x + offset - 0.5, (band / 4).clamp(2, 6), y_scale, false, color: colors[:foreground], series_index: index))
            end
            marks << label if label
          end
          next
        end
        drawable = points.map do |point|
          px = x_scale.map(point[:x])
          py = y_scale.map(point[:y])
          px && py && [px, py, point]
        end
        drawable.each do |px, _py, point|
          marks.concat(error_bar(point, px, 4, y_scale, false, color:, series_index: index)) if point && point[:low] && px.round(3).between?(clip[0], clip[2])
        end
        case item.type
        when :line, :step
          segments = drawable_segments(drawable, item.options[:gaps] == :connect)
          segments.each do |segment|
            next marks << lone_point(segment.first, index, color, item.options[:width] || 2, item.label) if segment.one?

            coordinates = segment.each_with_index.flat_map do |(px, py, _point), point_index|
              if item.type == :step && point_index.positive?
                [[px, segment[point_index - 1][1]], [px, py]]
              else
                [[px, py]]
              end
            end
            marks << { type: :line, class: "mark-line", series_index: index, points: coordinates, stroke: color, width: item.options[:width] || 2,
                       dash: item.options[:dash], cap: item.options[:cap], join: item.options[:join], title: item.label }
            marks.concat(segment.map { |point| lone_point(point, index, color, item.options[:width] || 2, item.label).merge(class: "line-point") }) if item.options[:points]
          end
        when :area
          if (layer = area_layers[index])
            next if layer.empty?

            lower, upper = [0, 1].map { |side| layer.map { |px, *sums| [px, baseline(y_scale, sums[side])] } }
            next marks << lone_point([*upper.first, item.points.first], index, color, 2, item.label) if upper.one?

            marks << { type: :polygon, class: "mark-area", series_index: index, points: upper + lower.reverse, fill: color, opacity: 0.6, title: item.label }
            marks << { type: :line, class: "series-area-line", series_index: index, points: upper, stroke: color, width: 2, title: item.label }
            next
          end
          drawable_segments(drawable, false).each do |segment|
            next marks << lone_point(segment.first, index, color, 2, item.label) if segment.one?

            zero = baseline(y_scale, 0)
            polygon = [[segment.first[0], zero]] + segment.map { |px, py, _| [px, py] } + [[segment.last[0], zero]]
            marks << { type: :polygon, class: "mark-area", series_index: index, points: polygon, fill: color, opacity: 0.28, title: item.label }
            marks << { type: :line, class: "series-area-line", series_index: index, points: segment.map { |px, py, _| [px, py] }, stroke: color, width: 2, title: item.label }
          end
        when :scatter
          valid = drawable.compact
          range = valid.filter_map { |_, _, point| point[:size] }.minmax
          # The border of a point would cover the translucent points below it.
          opacity = item.options[:opacity]
          border = opacity < 1 ? { opacity: } : { stroke: colors[:background] }
          valid.each do |px, py, point|
            radius = item.options[:radius]
            radius += (point[:size] - range[0]) / (range[1] - range[0]) * 5 if point[:size] && range && range[1] > range[0]
            marks << { type: :circle, class: "series-point", series_index: index, cx: px, cy: py, r: radius, fill: color, **border, stroke_width: [radius / 4.0, 1].min,
                       title: Tooltip.point(point, item.label, separator: ", ") }
          end
          if item.options[:trend]
            raise ArgumentError, "a trend line needs numbers or dates on the x axis" if x_scale.is_a?(Scales::Band)

            line = trend_line(valid, item.label)
            marks << { type: :line, class: "trend-line", series_index: index, stroke: color, width: 2, **line } if line
          end
        end
      end

      marks.map! { |mark| mark[:points] && !mark[:dash] ? mark.merge(points: thin(mark[:points])) : mark }

      # Circles are not clipped, so points outside the plot are left out.
      marks.reject! { |mark| mark[:type] == :circle && !(mark[:cx].round(3).between?(clip[0], clip[2]) && mark[:cy].round(3).between?(clip[1], clip[3])) }

      spans = []
      builder.notes.each do |note|
        color = note[:color] || colors[:axis]
        case note[:type]
        when :hspan, :vspan
          vertical = note[:type] == :vspan
          near, far = span_edges(note[:ends], vertical ? x_scale : y_scale, vertical ? [left, width - right] : [top, height - bottom])
          next unless near

          corners = vertical ? [[near, top], [far, top], [far, height - bottom], [near, height - bottom]] : [[left, near], [width - right, near], [width - right, far], [left, far]]
          spans << { type: :polygon, class: "span", points: corners, fill: color, opacity: 0.15, title: note[:label] }
          place = vertical ? { x: near + 4, y: top + 12, anchor: :start } : { x: width - right - 4, y: near + 12, anchor: :end }
          marks << { type: :text, text: note[:label], fill: color, size: 11, **place } if note[:label]
        when :hline
          y = y_scale.map(note[:value])
          if y
            marks << { type: :line, class: "rule-line", points: [[left, y], [width - right, y]], stroke: color, width: 1.5, dash: note[:dash] }
            marks << { type: :text, x: width - right - 4, y: y - 4, text: note[:label], fill: color, anchor: :end, size: 11 } if note[:label]
          end
        when :vline
          x = x_scale.map(note[:value])
          if x
            marks << { type: :line, class: "rule-line", points: [[x, top], [x, height - bottom]], stroke: color, width: 1.5, dash: note[:dash] }
            marks << { type: :text, x: x + 4, y: top + 12, text: note[:label], fill: color, anchor: :start, size: 11 } if note[:label]
          end
        when :text
          x = x_scale.map(note[:x])
          y = y_scale.map(note[:y])
          marks << annotation(note, x, y, marks, clip).merge(fill: color) if x && y
        end
      end

      # Spans lie behind the data.
      marks.unshift(*spans)

      if show_legend
        x, y = legend_position(builder.legend_options[:position], clip, legend_items.length, legend_width)
        x += y2_room if y2_scale && legend_beside
        # A legend within the plot lies on top of the marks, on a background that keeps it readable.
        target = legend_beside ? elements : marks
        unless legend_beside
          box = [[x - 6, y - 15], [x + legend_width - 2, y - 15], [x + legend_width - 2, y + (legend_items.length * 18) - 12], [x - 6, y + (legend_items.length * 18) - 12]]
          target << { type: :polygon, class: "legend-background", points: box, fill: colors[:background], opacity: 0.8 }
        end
        legend_items.each_with_index do |(label, color, type), index|
          current_y = y + (index * 18)
          target << if type == :band
                      { type: :polygon, points: [[x, current_y - 9], [x + 16, current_y - 9], [x + 16, current_y + 1], [x, current_y + 1]], fill: color, opacity: 0.22 }
                    else
                      { type: :line, points: [[x, current_y - 4], [x + 16, current_y - 4]], stroke: color, width: 2 }
                    end
          target << { type: :text, x: x + 22, y: current_y, text: label, fill: colors[:foreground], anchor: :start, size: 11 }
        end
      end
      Scene.new(width:, height:, background: colors[:background], clip:, marks:, elements:)
    end

    # The pixels where a span starts and ends within the plot, or nil outside of it. Categories count with their whole width.
    # Zero is infinitely far away on a logarithmic axis.
    def span_edges(ends, scale, limits)
      band = scale.is_a?(Scales::Band)
      places = ends.map { |value| value && scale.map(value) }
      return if ends.zip(places).any? { |value, place| value && !place && !(scale.is_a?(Scales::Log) && value.is_a?(Numeric)) }

      half = band ? scale.bandwidth / 2.0 : 0
      first, last = places.zip(scale.range).map { |place, limit| place || limit }.minmax
      edges = [first - half, last + half].map { |edge| edge.clamp(*limits) }
      edges if edges[0] < edges[1]
    end

    def axis_range(range, options) = options[:reverse] ? range.reverse : range

    # The margin that the last tick label needs on the right, where it is centered on its tick.
    def last_label_room(scale, label, available, options)
      last = options[:reverse] ? scale.ticks.first : scale.ticks.last
      overhang = (TextMetrics.width(label.call(last), 10) / 2) + 4
      scale.range = axis_range([0.0, 1.0], options)
      position = scale.map(last)
      position.positive? ? ((overhang - ((1 - position) * available)) / position).ceil : 0
    end

    def validate_axes(builder, left_series, right_series)
      series = left_series + right_series
      raise ArgumentError, "a histogram cannot share a chart with bars or boxes" if series.any? { |item| item.type == :histogram } && series.any? { |item| banded?(item) }

      if right_series.empty?
        raise ArgumentError, "y2_axis needs a mark with axis: :y2" if builder.y2_label_text || builder.y2_options.any?

        return
      end
      raise ArgumentError, "axis: :y2 needs another mark on the left y axis" if left_series.empty?
      raise ArgumentError, "horizontal marks cannot share a chart with axis: :y2" if left_series.any? { |item| item.options[:horizontal] }
      return unless [left_series, right_series].all? { |marks| marks.any? { |item| item.options[:stacked] } }

      raise ArgumentError, "stacked marks must share one y axis"
    end

    # Grid lines belong to the left axis, so the values of the right one get tick marks.
    def right_axis(scale, ticks, (_left, top, right, bottom), color)
      marks = ticks.flat_map do |tick, text|
        y = scale.map(tick)
        [{ type: :line, class: "axis-tick", points: [[right, y], [right + 4, y]], stroke: color, width: 1 },
         { type: :text, x: right + 8, y: y + 4, text:, fill: color, anchor: :start, size: 11 }]
      end
      [{ type: :line, class: "axis-line", points: [[right, top], [right, bottom]], stroke: color, width: 1 }, *marks]
    end

    def horizontal?(series) = series.any? { |item| banded?(item) && item.options[:horizontal] }

    # All values that the x axis and the left y axis have to show.
    def axis_values(builder, series)
      if horizontal?(series)
        positions = series.flat_map { |item| item.points.map { |point| point[:x] } }
        return [plotted_values(series) + (series.any? { |item| item.options[:stacked] } ? stacked_totals(series) : []), positions]
      end

      left_series = series.reject { |item| item.options[:axis] == :y2 }
      lines = builder.notes.flat_map { |note| { hline: [note[:value]], hspan: note[:ends] }.fetch(note[:type], []).compact }
      lines = [] if series.any? { |item| item.type == :heatmap }
      [series.flat_map { |item| item.points.flat_map { |point| [point[:x], point[:x0], point[:x1], point[:x2]].compact } },
       plotted_values(left_series) + stacked_totals(left_series) + lines]
    end

    def banded?(item) = %i[bar box].include?(item.type)

    # A band has the color of the next mark, usually the line that it belongs to.
    def series_colors(series, theme)
      others = 0
      colors = series.map do |item|
        color = item.color || Theme.series_color(others, theme)
        others += 1 unless item.type == :band
        color
      end
      series.each_index.map do |index|
        owner = (index...series.length).find { |later| series[later].type != :band } if series[index].type == :band && !series[index].color
        colors[owner || index]
      end
    end

    def plotted_values(series)
      points = series.flat_map(&:points)
      points.map { |point| point[:y] } + points.select { |point| point[:low] }.flat_map { |point| [point[:low], point[:high], *point[:outliers]] }
    end

    # Places the text beside a dot at its position, which would cover it, and on the other side where it would leave the plot.
    def annotation(note, x, y, marks, clip)
      side = { start: 1, middle: 0, end: -1 }.fetch(note[:anchor])
      if x.between?(clip[0], clip[2]) && y.between?(clip[1], clip[3])
        dots = marks.select { |mark| mark[:type] == :circle && (mark[:cx] - x).abs < 0.5 && (mark[:cy] - y).abs < 0.5 }
        gap = dots.empty? ? 0 : dots.map { |dot| dot[:r] }.max + 4
        width = TextMetrics.width(note[:text], 11)
        start = ->(direction) { x + (direction * gap) + ((direction - 1) / 2.0 * width) }
        fits = ->(direction) { start.call(direction) >= clip[0] && start.call(direction) + width <= clip[2] }
        side = -side if !fits.call(side) && fits.call(-side)
        if side.zero?
          y = y - gap - 9 < clip[1] ? y + gap + 9 : y - gap
        elsif gap.positive?
          y += 4
        end
        left = start.call(side)
        x += (side * gap) + left.clamp(clip[0], [clip[2] - width, clip[0]].max) - left
        y = y.clamp(clip[1] + 9, clip[3] - 3)
      end
      { type: :text, x:, y:, text: note[:text], anchor: { 1 => :start, 0 => :middle, -1 => :end }.fetch(side), size: 11 }
    end

    def value_format(options) = options[:value_format] || options[:format] || Ticks.method(:number_label)

    # Values just beyond the longest bars, which leave room for their labels on an axis without explicit limits.
    def value_label_room(series, options, length)
      items = series.select { |item| item.options[:show_values] && !item.options[:stacked] }
      points = items.flat_map(&:points).select { |point| point[:y] }
      low, high = [0.0, *points.flat_map { |point| point.values_at(:y, :low, :high).compact }].minmax
      room = 18
      room = points.map { |point| TextMetrics.width(value_format(options).call(point[:y]), 11) }.max.to_f + 10 if items.any? { |item| item.options[:horizontal] }
      margin = (high - low) * room / [length, room * 2].max
      [(low - margin if low.negative?), (high + margin if high.positive?)].compact
    end

    # Writes the value beyond the end of a bar and its error bar, or inside the bar where the plot ends or another bar follows.
    # Returns nil when the text does not fit into the bar.
    def bar_value(bar, point, text, stacked, scale, clip, color, horizontal:)
      left, top = [bar[:x], bar[:y]].zip(clip.first(2)).map(&:max)
      right, bottom = [bar[:x] + bar[:width], bar[:y] + bar[:height]].zip(clip.last(2)).map(&:min)
      width = TextMetrics.width(text, 11)
      common = { type: :text, class: "bar-value", series_index: bar[:series_index], text:, size: 11, title: bar[:title] }
      inside = common.merge(fill: Theme.text_on(bar[:fill])) if right - left >= width + 6 && bottom - top >= 13
      return inside&.merge(x: (left + right) / 2.0, y: ((top + bottom) / 2.0) + 4, anchor: :middle) if stacked

      negative = point[:y].negative?
      tip = scale.map(point[negative ? :low : :high] || point[:y]) || scale.range.first
      # Toward the left or the bottom, which is where low values are unless the axis is reversed.
      down = negative ^ (horizontal ? scale.range[0] > scale.range[1] : scale.range[0] < scale.range[1])
      if horizontal
        y = ((top + bottom) / 2.0) + 4
        fits = down ? tip - 5 - width >= clip[0] : tip + 5 + width <= clip[2]
        return common.merge(x: tip + (down ? -5 : 5), y:, fill: color, anchor: down ? :end : :start) if fits

        inside&.merge(x: down ? left + 5 : right - 5, y:, anchor: down ? :start : :end)
      else
        x = (left + right) / 2.0
        return common.merge(x:, y: tip + (down ? 13 : -5), fill: color, anchor: :middle) if tip.between?(clip[1] + 14, clip[3] - (down ? 16 : 0))

        inside&.merge(x:, y: down ? bottom - 4 : top + 12, anchor: :middle)
      end
    end

    def error_bar(point, position, cap, scale, horizontal, **)
      ends = point.values_at(:low, :high)
      ends.first ? whisker(position, ends, ends, cap, scale, horizontal, class: "error-bar", **) : []
    end

    # A line between two values with a cap at each tip. A cap outside the plot is left out, and the line stops at the edge.
    def whisker(position, values, tips, cap, scale, horizontal, color:, **attributes)
      place = ->(value) { scale.map(value) || scale.range.first }
      start, finish = values.map(&place).minmax
      first, last = scale.range.minmax
      return [] if start > last || finish < first

      caps = tips.map(&place).select { |value| value.round(3).between?(first, last) }
      segments = [[[position, start.clamp(first, last)], [position, finish.clamp(first, last)]]] + caps.map { |value| [[position - cap, value], [position + cap, value]] }
      segments.map { |points| { type: :line, points: horizontal ? points.map(&:reverse) : points, stroke: color, width: 1.5, unclipped: true, **attributes } }
    end

    def box_marks(point, center, width, scale, horizontal, color:, series_index:, background:, label:)
      place = ->(position, value) { horizontal ? [value, position] : [position, value] }
      left = center - (width / 2)
      right = center + (width / 2)
      q1, median, q3 = point.values_at(:q1, :y, :q3).map { |value| scale.map(value) || scale.range.first }
      whiskers = [%i[q1 low], %i[q3 high]].flat_map do |side, tip|
        whisker(center, point.values_at(side, tip), [point[tip]], width / 4, scale, horizontal, color:, class: "box-whisker", series_index:)
      end
      # The outline starts in the middle of a side, so its ends meet without a notch.
      outline = [[center, q1], [right, q1], [right, q3], [left, q3], [left, q1], [center, q1]].map { |position, value| place.call(position, value) }
      outliers = point[:outliers].filter_map { |value| (position = scale.map(value)) && [value, position] }.map do |value, position|
        cx, cy = place.call(center, position)
        { type: :circle, class: "box-outlier", series_index:, cx:, cy:, r: 3, fill: color, stroke: background, stroke_width: 1, title: Tooltip.point({ x: point[:x], y: value }, label) }
      end
      [*whiskers,
       { type: :polygon, class: "box-mark", series_index:, points: outline, fill: color, opacity: 0.28, title: Tooltip.box(point, label) },
       { type: :line, class: "box-outline", series_index:, points: outline, stroke: color, width: 1.5 },
       { type: :line, class: "box-median", series_index:, points: [place.call(left, median), place.call(right, median)], stroke: color, width: 3 },
       *outliers]
    end

    # Many points in the same quarter of a pixel look like a vertical line, so its ends stand for all of them.
    def thin(points)
      points.chunk_while { |a, b| (a[0] * 4).floor == (b[0] * 4).floor }.flat_map do |column|
        next column if column.length <= 4

        lowest, highest = column.each_index.minmax_by { |index| column[index][1] }
        column.values_at(*[0, lowest, highest, -1 % column.length].uniq.sort)
      end
    end

    # The line with the smallest squared distances. Fitting places on the chart makes it straight on logarithmic axes too.
    def trend_line(points, label)
      xs, ys = [0, 1].map { |side| points.map { |point| point[side] } }
      mean_x, mean_y = [xs, ys].map { |values| values.sum / [values.length, 1].max }
      spread_x, spread_y = [[xs, mean_x], [ys, mean_y]].map { |values, mean| values.sum { |value| (value - mean)**2 } }
      return unless spread_x.positive?

      shared = xs.zip(ys).sum { |x, y| (x - mean_x) * (y - mean_y) }
      fit = " (R² #{((shared**2) / (spread_x * spread_y)).round(2)})" if spread_y.positive?
      { points: xs.minmax.map { |x| [x, mean_y + ((x - mean_x) * shared / spread_x)] }, title: [label, "Trend#{fit}"].compact.join("\n") }
    end

    # A line needs two points, so a point between gaps is drawn as a dot.
    def lone_point((x, y, point), series_index, color, line_width, label)
      { type: :circle, class: "lone-point", series_index:, cx: x, cy: y, r: line_width + 1, fill: color, stroke: color, title: Tooltip.point(point, label) }
    end

    def build_scale(values, options, axis, series)
      explicit = options[:scale] || options[:type]
      horizontal_bar = series.any? { |item| banded?(item) && item.options[:horizontal] }
      heatmap = series.any? { |item| item.type == :heatmap }
      bar_band = heatmap || series.any? { |item| banded?(item) && ((item.options[:horizontal] && axis == :y) || (!item.options[:horizontal] && axis == :x)) }
      histogram_axis = axis == :x && series.any? { |item| item.type == :histogram }
      value_axis = axis == (horizontal_bar ? :x : :y)
      if bar_band && explicit && explicit != :band
        raise ArgumentError, "bar, box, and heatmap categories must use a band scale"
      elsif histogram_axis && explicit == :band
        raise ArgumentError, "histogram x axis must use a numeric scale"
      elsif explicit == :time || explicit == "time" || (explicit.nil? && !bar_band && values.any? { |value| value.is_a?(::Time) || value.is_a?(Date) })
        Scales::Time.new(values, options)
      elsif explicit == :band || (explicit.nil? && !histogram_axis && (bar_band || values.any? { |value| !value.nil? && !value.is_a?(Numeric) && !Data.number(value) }))
        scale = Scales::Band.new(values, options)
        # A table reads from the top, while the y axis starts at the bottom.
        heatmap && axis == :y ? Scales::Band.new(scale.domain.reverse) : scale
      elsif explicit == :log
        warn "Inkplot ignores zero and negative values on a log axis." if values.any? { |value| (number = Data.number(value)) && !number.positive? }
        options = { min: log_minimum(values) }.compact.merge(options) if value_axis && series.any? { |item| %i[bar histogram].include?(item.type) }
        Scales::Log.new(values, options)
      else
        raise ArgumentError, "unknown #{axis}-axis scale: #{explicit}" if explicit && explicit != :linear

        include_zero = series.any? do |item|
          (axis == :y && %i[bar area histogram].include?(item.type) && !item.options[:horizontal]) ||
            (axis == :x && item.type == :bar && item.options[:horizontal])
        end
        Scales::Linear.new(values, options, include_zero: include_zero)
      end
    end

    def baseline(scale, value)
      scale.map(!value.positive? && scale.is_a?(Scales::Log) ? scale.domain.first : value)
    end

    def log_minimum(values)
      low = values.filter_map { |value| Data.number(value) }.select(&:positive?).min
      return unless low

      decade = 10.0**Math.log10(low).floor
      decade < low ? decade : decade / 10
    end

    def ticks(scale)
      scale.ticks
    end

    # Replaces the values of marks with `stacked: :percent` by their shares of the sum at their position.
    def with_shares(series)
      parts, others = series.select { |item| item.options[:stacked] }.partition { |item| item.options[:stacked] == :percent }
      return series if parts.empty?

      raise ArgumentError, "all stacked marks need stacked: :percent, or none of them" if others.any?

      values = parts.flat_map { |item| item.points.select { |point| point[:y] }.map { |point| [[item.type, point[:x]], point[:y]] } }
      raise ArgumentError, "stacked: :percent needs values of 0 or more" if values.any? { |_, value| value.negative? }

      sums = values.group_by(&:first).transform_values { |pairs| pairs.sum(&:last).to_f }
      series.map do |item|
        next item unless parts.include?(item)

        points = item.points.map do |point|
          sum = sums[[item.type, point[:x]]] if point[:y]
          point.merge(y: (point[:y] / sum if sum&.positive?), whole: point[:y])
        end
        item.dup.tap { |copy| copy.points = points }
      end
    end

    def percent_axis(options, series)
      return options if options[:format] || series.none? { |item| item.options[:stacked] == :percent }

      options.merge(format: Ticks.method(:percent_label), value_format: Tooltip.method(:share))
    end

    def stacked_totals(series)
      # Shares add up to one, but not exactly.
      return [0.0, 1.0] if series.any? { |item| item.options[:stacked] == :percent }

      series.select { |item| %i[bar area].include?(item.type) && item.options[:stacked] }
            .flat_map { |item| item.points.map { |point| [[item.type, point[:x]], point[:y] || 0] } }.group_by(&:first).values.flat_map do |values|
        [values.sum { |_, value| [value, 0].max }, values.sum { |_, value| [value, 0].min }]
      end
    end

    # Maps the index of each stacked area to its positions along the x axis with the sums below and above it. An area without a value
    # at the position of another one is as thin as a line there, so the areas always meet.
    def stacked_layers(series, x_scale)
      areas = series.each_index.select { |index| series[index].type == :area && series[index].options[:stacked] }
      values = areas.map do |index|
        series[index].points.each_with_object(Hash.new(0)) { |point, sums| (px = x_scale.map(point[:x])) && sums[px] += point[:y] || 0 }
      end
      positions = values.flat_map(&:keys).uniq.sort
      sums = positions.map { 0 }
      areas.zip(values).to_h do |index, heights|
        below = sums
        sums = below.zip(positions).map { |sum, px| sum + heights[px] }
        [index, positions.zip(below, sums)]
      end
    end

    def drawable_segments(points, connect)
      values = connect ? points.compact : points
      values.each_with_object([[]]) do |point, segments|
        if point
          segments.last << point
        elsif !connect && !segments.last.empty?
          segments << []
        end
      end.reject(&:empty?)
    end

    def legend_position(position, clip, count, legend_width = 120)
      x0, y0, x1, y1 = clip
      case position.to_sym
      when :top_left then [x0 + 8, y0 + 18]
      when :bottom_left then [x0 + 8, y1 - (count * 18)]
      when :bottom_right then [x1 + 12, y1 - (count * 18)]
      when :top then [((x0 + x1) / 2.0) - (legend_width / 2), y0 + 16]
      when :bottom then [((x0 + x1) / 2.0) - (legend_width / 2), y1 - (count * 18)]
      else [x1 + 12, y0 + 18]
      end
    end
  end
end
