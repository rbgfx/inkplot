# frozen_string_literal: true

require "csv"

RSpec.describe "The scales and numbers of Inkplot charts" do
  max = Float::MAX

  def in_zone(name)
    previous = ENV.fetch("TZ", nil)
    ENV["TZ"] = name
    yield
  ensure
    ENV["TZ"] = previous
  end

  describe "data" do
    data = Inkplot::Data

    it "reads vectors, records, and hashes as points" do
      record = Struct.new(:name, :value)
      expect(data.points([record.new("a", 1), record.new("b", "2")]).map { |point| point.values_at(:x, :y) }).to eq([["a", 1.0], ["b", 2.0]])
      table = CSV.parse("a,b\n1,2\n3,x\n", headers: true)
      expect(data.points(table, x: "a", y: "b").map { |point| point.values_at(:x, :y) }).to eq([["1", 2.0], ["3", nil]])
      columns = { "a" => [1, 2], "b" => [3, 4], "c" => [5, 6] }
      expect(data.points(columns, x: :a, y: :b, size: :c)).to eq([{ x: 1, y: 3.0, size: 5.0 }, { x: 2, y: 4.0, size: 6.0 }])
      expect(data.points({ "a" => 1, "b" => 2 }, x: :missing, y: :a)).to eq([{ x: "a", y: 1.0 }, { x: "b", y: 2.0 }])
      expect([nil, "1e3", " 4 ", 2r, max.to_i * 10, "NaN", Complex(1, 2)].map { |value| data.number(value) }).to eq([nil, 1000.0, 4.0, 2.0, nil, nil, nil])
    end

    it "takes errors for one side or none" do
      points = Array.new(4) { |index| { x: index, y: 10.0 } }
      ends = data.with_errors(points, points, [[nil, 2], [1, nil], [nil, nil], 3]).map { |point| point.values_at(:low, :high) }
      expect(ends).to eq([[10, 12], [9, 10], [nil, nil], [7, 13]])
    end

    it "needs the place and the value of each cell of a heatmap" do
      cells = [{ a: 1, b: "x", c: 3 }, { a: nil, b: "x", c: 4 }, { a: 2, b: nil, c: 5 }]
      expect(Inkplot::Heatmap.points(cells, x: :a, y: :b, value: :c)).to eq([{ x: 1, y: "x", value: 3.0 }])
      expect { Inkplot::Heatmap.points(cells, x: :a, y: :b) }.to raise_error(ArgumentError, /heatmap needs a hash of rows/)
    end
  end

  describe "histograms" do
    bins = ->(values, count) { Inkplot::Histogram.points(values, count).map { |bin| bin.values_at(:x0, :x1, :y) } }

    it "leave out what is not a number or not in a bin" do
      expect(bins.call([1, nil, "x", "2", -9, 9, 3], [0, 2, 3])).to eq([[0, 2, 1], [2, 3, 2]])
      expect { bins.call([nil, "x"], 2) }.to raise_error(ArgumentError, "histogram needs at least one finite numeric value")
      [[1], [1, 1], [1, nil], [1, "x"]].each { |edges| expect { bins.call([1], edges) }.to raise_error(ArgumentError, /edges must be finite and strictly increasing/) }
    end

    it "have a width when all values are the same" do
      expect(bins.call([4, 4], 2)).to eq([[3.5, 4, 0], [4, 4.5, 2]])
      expect(bins.call([1e16], 1)).to eq([[1e16.prev_float, 1e16.next_float, 1]])
      expect([max, -max].map { |value| bins.call([value], 1) }).to eq([[[max.prev_float, max, 1]], [[-max, -max.prev_float, 1]]])
    end

    it "divide the whole range of numbers evenly" do
      points = Inkplot::Histogram.points([-max, max], 4)
      expect((points.map { |bin| bin[:x0] / max } + [points.last[:x1] / max]).map { |share| share.round(9) }).to eq([-1, -0.5, 0, 0.5, 1])
      expect(Inkplot::Histogram.points([-max, max], 1).first[:x]).to eq(0)
    end

    it "choose as many bins as the number and the spread of the values need" do
      expect(bins.call((0...1000).map { |index| index / 1000.0 }, :auto).length).to eq(10)
      expect(bins.call((0...8).map { |index| index * 10 }, :auto).length).to eq(2)
      # Two whole numbers or more for each bin are enough to show no gaps.
      expect(bins.call((0..20).to_a * 30, :auto).length).to eq(9)
      expect(bins.call((0..20).to_a * 50, :auto).first(2)).to eq([[-0.5, 0.5, 50], [0.5, 1.5, 50]])
      expect(bins.call([0, 0.5, 1] * 9, :auto).first.first).to eq(0)
    end
  end

  describe "labels of numbers" do
    ticks = Inkplot::Ticks

    it "are exact, or scientific when they are very small or large" do
      labels = { 0 => "0", 123_456_789.5 => "123456789.5", 1e-6 => "0.000001", -9e-7 => "-9e-07", 1e15 => "1e+15", 999_999_999_999_999 => "999999999999999", Float::INFINITY => "Infinity" }
      expect(labels.keys.map { |value| ticks.number_label(value) }).to eq(labels.values)
      expect(ticks.compact_label(999_995)).to eq("999.995k")
    end
  end

  describe "a linear axis" do
    linear = ->(*arguments, **options) { Inkplot::Scales::Linear.new(*arguments, **options) }

    it "has a range without values, and around a single one" do
      expect(linear.call([]).domain).to eq([0, 1])
      expect([5, -5, 0].map { |value| linear.call([value]).domain }).to eq([[4.5, 5.5], [-5.5, -4.5], [-1, 1]])
      expect([linear.call([5], min: 5), linear.call([5], max: 5)].map { |scale| scale.domain.map { |value| value.round(9) } }).to eq([[5, 5.6], [4.4, 5]])
      expect([linear.call([0], min: 0).domain, linear.call([0], max: 0).domain]).to eq([[0, 1], [-1, 0]])
    end

    it "rejects ends that are no numbers or not in order" do
      expect { linear.call([1], min: "low") }.to raise_error(ArgumentError, "linear axis minimum must be numeric")
      [[2, 2], [3, 2]].each { |min, max| expect { linear.call([1], min:, max:) }.to raise_error(ArgumentError, "linear axis minimum must be less than maximum") }
    end

    it "reaches over the whole range of numbers" do
      scale = linear.call([0], min: -max, max: max / 2)
      scale.range = [0, 300]
      expect([-max, -max / 2, 0, max / 2, nil].map { |value| scale.map(value)&.round(6) }).to eq([0, 100, 200, 300, nil])
    end
  end

  describe "a logarithmic axis" do
    log = ->(*arguments, **options) { Inkplot::Scales::Log.new(*arguments, options) }

    it "has a range without values, and above a single one" do
      expect([log.call([]).domain, log.call([-3, 0]).domain, log.call([5]).domain]).to eq([[1, 10], [1, 10], [5, 50]])
    end

    it "rejects ends that are not positive or not in order" do
      [0, -1, "low"].each { |min| expect { log.call([1], min:) }.to raise_error(ArgumentError, "log axis minimum must be finite and positive") }
      [[5, 5], [6, 5]].each { |min, max| expect { log.call([7], min:, max:) }.to raise_error(ArgumentError, "log axis minimum must be less than maximum") }
      expect { log.call([5], min: 10) }.to raise_error(ArgumentError, "log axis minimum must be less than maximum")
    end

    it "places the powers of ten at equal distances, with steps between them only in a short range" do
      scale = log.call([10, 100_000])
      scale.range = [100, 500]
      expect([10, 100, 1000, 100_000, 0].map { |value| scale.map(value)&.round(6) }).to eq([100, 200, 300, 500, nil])
      expect([[1, 100], [1, 1000], [3, 40], [4, 11], [6, 19]].map { |ends| log.call(ends).ticks }).to eq(
        [[1, 2, 5, 10, 20, 50, 100], [1, 10, 100, 1000], [5, 10, 20], [5, 10], [10, 15]]
      )
    end
  end

  it "keeps categories that the order of an axis does not name behind the others" do
    expect(Inkplot::Scales::Band.new(%w[a b c], order: %w[c x a]).domain).to eq(%w[c a b])
    empty = Inkplot::Scales::Band.new([])
    empty.range = [20, 120]
    expect(empty.bandwidth).to eq(100)
  end

  describe "a time axis" do
    year = 365.2425 * 86_400
    steps = {
      second: { 1 => 1, 5 => 5, 15 => 15, 30 => 30 }, minute: { 1 => 60, 5 => 300, 15 => 900, 30 => 1800 }, hour: { 1 => 3600, 3 => 10_800, 6 => 21_600, 12 => 43_200 },
      day: { 1 => 86_400, 2 => 172_800 }, week: { 1 => 604_800, 2 => 1_209_600 }, month: [1, 2, 3, 6].to_h { |count| [count, year * count / 12] }, year: [1, 2, 5, 10].to_h { |count| [count, year * count] }
    }.flat_map { |unit, counts| counts.map { |count, seconds| [unit, count, seconds] } }
    time = ->(*values, **options) { Inkplot::Scales::Time.new(values, options) }

    it "takes the step that is nearest to a fifth of the range" do
      steps.each_cons(2) do |shorter, longer|
        middle = 5 * Math.sqrt(shorter[2] * longer[2])
        expect([middle * (1 - 1e-9), middle * (1 + 1e-9)].map { |span| Inkplot::Ticks.time_interval(span) }).to eq([shorter.first(2), longer.first(2)])
      end
    end

    it "has a tick at every place of its step, in the time zone of the values" do
      random = Random.new(3)
      steps.product([0, 32_400, -12_600]).each do |(unit, count, seconds), offset|
        first = Time.new(1969, 2, 3, 4, 5, 6, offset).to_i + random.rand(2_000_000_000)
        last = first + (seconds * 5).round
        expected =
          if %i[day week month year].include?(unit)
            (Time.at(first).getlocal(offset).to_date..Time.at(last).getlocal(offset).to_date).select do |date|
              case unit
              when :day then ((date - Date.new(1970, 1, 1)) % count).zero?
              when :week then ((date - Date.new(1970, 1, 5)) % (7 * count)).zero?
              when :month then date.day == 1 && ((date.month - 1) % count).zero?
              else date.yday == 1 && (date.year % count).zero?
              end
            end.map { |date| Time.new(date.year, date.month, date.day, 0, 0, 0, offset) }.select { |tick| tick.to_i.between?(first, last) }
          else
            (first..last).lazy.select { |second| ((second + offset) % seconds).zero? }.first(9).map { |second| Time.at(second).getlocal(offset) }
          end
        ticks = Inkplot::Ticks.time(first, last, offset: offset)
        expect(ticks).to eq(expected), "#{count} #{unit} #{offset}"
        expect(ticks.map(&:utc_offset).uniq).to eq([offset])
      end
    end

    it "has a range around a single time" do
      now = Time.utc(2026, 5, 4, 3)
      expect(time.call(now).domain).to eq([now.to_f - 1800, now.to_f + 1800])
      expect(time.call(now, min: now).domain).to eq([now.to_f, now.to_f + 3600])
      expect(time.call(now, max: now).domain).to eq([now.to_f - 3600, now.to_f])
      expect { time.call }.to raise_error(ArgumentError, "time axis needs at least one date or time value")
      [[now, now], [now + 1, now]].each { |min, max| expect { time.call(now, min:, max:) }.to raise_error(ArgumentError, "time axis minimum must be less than maximum") }
    end

    it "takes only times of one zone, also for its ends" do
      utc = Time.utc(2026, 5, 4)
      day = DateTime.new(2026, 5, 4, 12, 30, 0, "+02:00")
      expect { time.call(1) }.to raise_error(ArgumentError, "time axis needs Time or Date values")
      { min: "minimum", max: "maximum" }.each do |name, text|
        expect { time.call(utc, name => 5) }.to raise_error(ArgumentError, "time axis #{text} must be a Time or Date")
        expect { time.call(utc, name => day) }.to raise_error(ArgumentError, "time axis values must use the same time zone")
      end
      expect { time.call(utc, day) }.to raise_error(ArgumentError, "time axis values must use the same time zone")
      expect { time.call(utc, Time.new(2026, 5, 5, 0, 0, 0, "+00:00")) }.to raise_error(ArgumentError, "time axis values must use the same time zone")
      expect(time.call(utc, min: Date.new(2026, 5, 3)).domain).to eq([utc.to_f - 86_400, utc.to_f])
    end

    it "shows a DateTime in its own zone" do
      scale = time.call(DateTime.new(2026, 5, 4, 12, 30, 0, "+02:00"), DateTime.new(2026, 5, 4, 14, 30, 0, "+02:00"))
      scale.range = [0, 100]
      expect(scale.domain).to eq([Time.utc(2026, 5, 4, 10, 30).to_f, Time.utc(2026, 5, 4, 12, 30).to_f])
      expect(scale.ticks.map { |tick| scale.format(tick) }).to eq(%w[12:30 13:00 13:30 14:00 14:30])
      expect(scale.format(DateTime.new(2026, 5, 4, 11, 0, 0, "+00:00"))).to eq("13:00")
      expect([scale.map(DateTime.new(2026, 5, 4, 11, 30)), scale.map(5), scale.map(nil), scale.map("noon")]).to eq([50, nil, nil, nil])
    end

    it "follows the clock where it is changed in spring and autumn" do
      in_zone("America/New_York") do
        days = time.call(Time.local(2026, 3, 6), Time.local(2026, 3, 11))
        months = time.call(Time.local(2026, 1, 1), Time.local(2026, 6, 1))
        expect(months.ticks).to eq((1..6).map { |month| Time.local(2026, month, 1) })
        expect(days.format(Date.new(2026, 3, 9))).to eq("2026-03-09")
        expect(days.format(DateTime.new(2026, 3, 9, 1, 0, 0, "+00:00"))).to eq("2026-03-08")
        expect(days.format(Time.utc(2026, 3, 9, 1))).to eq("2026-03-08")
        expect(time.call(Time.local(2026, 3, 6), Date.new(2026, 3, 11)).domain.last).to eq(Time.local(2026, 3, 11).to_f)
        expect(time.call(Time.local(2026, 3, 6), max: Time.local(2026, 3, 11)).domain.last).to eq(Time.local(2026, 3, 11).to_f)
        expect { time.call(Time.local(2026, 3, 6), max: DateTime.new(2026, 3, 11)) }.to raise_error(ArgumentError, "time axis values must use the same time zone")
        expect { time.call(Time.local(2026, 3, 6), max: Time.utc(2026, 3, 11)) }.to raise_error(ArgumentError, "time axis values must use the same time zone")
      end
    end
  end

  it "shortens a text to what fits, or to three dots" do
    metrics = Inkplot::TextMetrics
    expect(%w[a é 日].map { |text| metrics.width(text, 100).round(6) }).to eq([58, 58, 100])
    expect(metrics.fit(12_345, metrics.width("12345"))).to eq("12345")
    expect(metrics.fit("ab cdefg", metrics.width("ab c..."))).to eq("ab c...")
    expect(metrics.fit("ab cdefg", metrics.width("ab c...") - 0.1)).to eq("ab...")
    expect([metrics.fit("abcdefg", metrics.width("a...")), metrics.fit("abcdefg", 1)]).to eq(%w[a... ...])
  end

  it "lightens repeated colors on a dark background" do
    expect([[8, :light], [8, :dark], [0, :dark]].map { |index, theme| Inkplot::Theme.series_color(index, theme) }).to eq(%w[#0072B2 #4799C8 #0072B2])
  end
end
