# frozen_string_literal: true

RSpec.describe "The places and limits of Inkplot charts" do
  # The plot reaches from 42 to 642 and from 18 to 318, unless a label needs more room.
  def scene(width: 660, height: 352, **, &) = Inkplot.plot(**, &).scene(width:, height:)

  def marks(**options, &)
    scene(**options, &).marks.map { |mark| mark.transform_values { |value| value.is_a?(Float) ? value.round(2) : value } }
  end

  def named(list, name) = list.select { |mark| mark[:class] == name }
  def texts(list) = list.select { |mark| mark[:type] == :text }

  def axes(plot, low: 0, high: 10, **)
    plot.x_axis(min: 0, max: 10)
    plot.y_axis(min: low, max: high, **)
  end

  metrics = Inkplot::TextMetrics

  it "rejects options with the values that it knows" do
    {
      "chart dimensions must be at least 120×100" => [->(plot) { plot.line([1]) }, { width: 119, height: 100 }],
      "theme must be :light or :dark" => [->(plot) { plot.line([1]) }, { theme: :blue }],
      "chart has no data marks" => [->(_plot) {}, {}],
      "format must be :thousands, :percent, :compact, or respond to call" => [->(plot) { plot.x_axis(format: :money) }, {}],
      "annotation text must not be empty" => [->(plot) { plot.annotate(1, 1, nil) }, {}],
      "annotation anchor must be :start, :middle, or :end" => [->(plot) { plot.annotate(1, 1, "a", anchor: :left) }, {}],
      "gaps must be :break or :connect" => [->(plot) { plot.line([1], gaps: :skip) }, {}],
      "line join must be :miter, :round, or :bevel" => [->(plot) { plot.line([1], join: :sharp) }, {}],
      "a band needs its low and high values, as arrays or as the record keys low: and high:" => [->(plot) { plot.band([{ a: 1 }], x: :a, low: :a) }, {}],
      "histogram x axis must use a numeric scale" => [->(plot) { plot.x_axis(type: :band).then { plot.histogram([1, 2]) } }, {}],
      "unknown y-axis scale: cubic" => [->(plot) { plot.y_axis(scale: :cubic).then { plot.line([1]) } }, {}],
      "horizontal marks cannot share a chart with axis: :y2" => [->(plot) { plot.bar(%w[a], [1], horizontal: true).line(%w[a], [1], axis: :y2) }, {}]
    }.each do |message, (block, options)|
      expect { Inkplot.plot(**options, &block).to_svg }.to raise_error(ArgumentError, message)
    end
    expect { Inkplot.line([1]).to_svg(width: 640, height: 99) }.to raise_error(ArgumentError, "chart dimensions must be at least 120×100")
    expect { Inkplot.line([1]).to_svg(width: 119, height: 100) }.to raise_error(ArgumentError, "chart dimensions must be at least 120×100")
    expect(Inkplot.line([1]).to_svg(width: "120", height: "100")).to include('width="120" height="100"')
    expect { Inkplot::Builder.new.add("donut", []) }.to raise_error(ArgumentError, /unsupported chart mark: donut; use line, step/)
    expect(Inkplot::Builder.new.add("line", []).series.first.type).to eq(:line)
  end

  it "writes the title of a grid in the middle of its first 36 pixels" do
    chart = Inkplot.line([1, 2])
    title = ->(text) { Inkplot::Renderers::SVG.render(Inkplot.grid([chart], title: text).send(:title_scene, 300))[%r{<text.*?</text>}] }
    expect(title.call("Title")).to match(/x="150(?:\.0)?" y="26".*font-size="18".*>Title</)
    expect(title.call("M" * 25)).to include(">#{"M" * 24}".sub("M" * 3, "")).and include("...<")
    expect(title.call("M" * 24)).to include(">#{"M" * 24}<")
  end

  it "rounds the edges of a bin to a hundredth of its width" do
    bin = ->(from, to) { Inkplot::Tooltip.bin({ x0: from, x1: to, y: 3 }, nil) }
    expect([[0.123456, 0.423456], [10.4, 260.6], [1.2345, 4.2345]].map { |edges| bin.call(*edges) }).to eq(["0.123 to 0.423: 3", "10 to 261: 3", "1.23 to 4.23: 3"])
    expect(bin.call(-Float::MAX, Float::MAX)).to match(/\A-1.7976931e\+308 to 1.7976931e\+308: 3\z/)
  end

  describe "a heatmap" do
    it "tints its cells from the lowest to the highest value" do
      cells = named(marks { |plot| plot.heatmap({ "a" => { "x" => 10, "y" => 15, "z" => 20 } }) }, "heatmap-cell")
      mix = ->(share) { "##{[255, 255, 255].zip([0x00, 0x72, 0xB2]).map { |from, to| format("%02X", (from + ((to - from) * share)).round) }.join}" }
      expect(cells.map { |cell| cell[:fill] }).to eq([0.08, 0.54, 1].map(&mix))
    end

    it "writes its values where all of them fit, and leaves gaps between cells of more than four pixels" do
      [*(150..260).step(7), *(400..800).step(41)].product([100, 146, 153, 159, 166, 173, 210]).each do |width, height|
        rows = (1..8).to_h { |row| [row.to_s, (1..12).to_h { |column| [column.to_s, row * column] }] }
        drawn = scene(width:, height:) { |plot| plot.heatmap(rows) }
        left, top, right, bottom = drawn.clip
        size = [(right - left) / 12.0, (bottom - top) / 8.0]
        cell = named(drawn.marks, "heatmap-cell").first
        gap = size.min > 4 ? 1 : 0
        expect(cell.values_at(:width, :height).map { |value| value.round(6) }).to eq(size.map { |value| (value - gap).round(6) })
        expect(texts(drawn.marks).length).to eq(size[1] >= 14 && metrics.width("96", 11) <= size[0] - 4 ? 96 : 0), "#{width} #{height}"
      end
    end
  end

  describe "labels" do
    letters = ->(count) { ->(_value) { "M" * count } }

    it "are cut off at the room that they have" do
      drawn = scene(width: 300, height: 170, title: "T" * 90) do |plot|
        plot.x_axis(label: "X" * 90)
        plot.y_axis(label: "Y" * 90, format: letters.call(60))
        plot.y2_axis(label: "Z" * 90, format: ->(_value) { "R" * 60 })
        plot.line([1, 2, 3])
        plot.line([1, 2, 3], axis: :y2)
      end
      left, _, right, = drawn.clip
      center = (left + right) / 2.0
      shown = texts(drawn.elements).map { |text| text[:text] }
      expect(shown).to include(
        metrics.fit("T" * 90, 260, 15), metrics.fit("X" * 90, ([center, 300 - center].min * 2) - 8, 11), metrics.fit("Y" * 90, 162, 11), metrics.fit("Z" * 90, 162, 11),
        metrics.fit("M" * 60, left - 18 - 14, 11), metrics.fit("R" * 60, 120, 11)
      )
      narrow = scene(width: 240, height: 100) { |plot| plot.y2_axis(format: ->(_value) { "R" * 60 }).then { plot.line([1, 2]).line([1, 2], axis: :y2) } }
      expect(texts(narrow.elements).map { |text| text[:text] }).to include(metrics.fit("R" * 60, 106, 11))
    end

    it "of the x axis turn only when they are wider than their part and the chart is high enough" do
      [179, 180].product((1..14).to_a, [3, 12, 60]).each do |height, count, categories|
        names = Array.new(categories) { |index| "n#{index}".ljust(count, "n") }
        drawn = scene(width: 400, height:) { |plot| plot.line(names, [1] * categories) }
        left, _, right, bottom = drawn.clip
        labels = texts(drawn.elements).select { |text| text[:size] == 10 }
        longest = names.map { |name| metrics.width(name, 10) }.max
        turned = height >= 180 && longest + 4 > (400 - 18 - 42) / categories.to_f
        expect(labels.map { |label| label[:rotate] }.uniq).to eq([turned ? -45 : nil])
        stride = ((turned ? 14 : longest + 4) / [(right - left) / categories.to_f, 1].max).ceil
        expect(labels.length).to eq((categories / [stride, categories].min.to_f).ceil), "#{height} #{count} #{categories}"
        room = ->(x) { turned ? [longest, height * 0.5, (x - 11) * Math.sqrt(2)].min : longest }
        expect(labels.map { |label| label[:text] }).to eq(labels.map { |label| metrics.fit(names[((label[:x] - left) / (right - left) * categories).floor], room.call(label[:x]), 10) })
        expect(height - bottom).to eq(34 + (turned ? ([longest, height * 0.5].min * Math.sqrt(0.5)).ceil : 0))
      end
    end

    it "that lean to the left get up to 130 pixels" do
      left = ->(count, names) { scene(width: 640, height: 640) { |plot| plot.line(Array.new(count) { |index| index.to_s.ljust(names, "n") }, [1] * count) }.clip.first }
      expect(left.call(60, 90)).to eq(130)
      # The middle of the first of 60 categories is 1/120 of the plot away from its edge.
      expect(left.call(60, 20)).to eq(((((116 * Math.sqrt(0.5)).ceil + 12) - (622 / 120.0)) / (1 - (1 / 120.0))).ceil)
    end

    it "of a legend appear once for each name, beginning with two" do
      names = ->(*labels) { texts(scene { |plot| labels.each { |label| plot.line([1, 2], label:) } }.elements).filter_map { |text| text[:text] if text[:anchor] == :start } }
      expect([names.call("a", "a"), names.call("a", "a", "b")]).to eq([[], %w[a b]])
    end
  end

  describe "the value of a bar" do
    it "is written when all of them fit beside the other bars" do
      (150..420).step(9).to_a.product([1, 2, 3]).each do |size, series|
        upright = scene(width: size) { |plot| series.times { plot.bar(%w[a b c d], [123, 45, 6, nil], show_values: true) } }
        band = (upright.clip[2] - upright.clip[0]) / 4.0
        fits = metrics.width("123", 11) <= band * (series == 1 ? 1 : 0.82 / series)
        expect(named(upright.marks, "bar-value").length).to eq(fits ? 3 * series : 0), "#{size} #{series}"

        across = scene(height: size) { |plot| series.times { plot.bar((1..12).map(&:to_s), [5] * 12, show_values: true, horizontal: true) } }
        band = (across.clip[3] - across.clip[1]) / 12.0
        expect(named(across.marks, "bar-value").length).to eq(if band * (series == 1 ? 1 : 0.72 / series) >= 11
                                                                12 * series
                                                              else
                                                                0
                                                              end), "#{size} #{series} across"
      end
    end

    it "moves inside of a horizontal bar when five pixels beyond its end it would leave the plot" do
      value = lambda do |number, **options|
        drawn = marks { |plot| plot.x_axis(min: -5, max: 5, format: ->(_value) { "MMM" }).then { plot.bar(%w[a b], [number, nil], horizontal: true, show_values: true, **options) } }
        named(drawn, "bar-value").first&.values_at(:x, :anchor)
      end
      expect([4.59, 4.6, -4.59, -4.6].map(&value)).to eq([[622.4, :start], [613, :end], [61.6, :end], [71, :start]])
      # Three letters and the space around them need 25.14 pixels of a part of a stack.
      expect([value.call(0.41, stacked: true), value.call(0.42, stacked: true)]).to eq([nil, [354.6, :middle]])
    end

    it "stands on the other side when the axis is reversed" do
      upright = marks { |plot| plot.y_axis(min: -5, max: 5, reverse: true).then { plot.bar(%w[a b], [3, -2], show_values: true) } }
      expect(named(upright, "bar-value").map { |mark| mark[:y] }).to eq([271, 103])
      across = marks { |plot| plot.x_axis(min: -5, max: 5, reverse: true).then { plot.bar(%w[a b], [3, -2], show_values: true, horizontal: true) } }
      expect(named(across, "bar-value").map { |mark| mark.values_at(:x, :anchor) }).to eq([[157, :end], [467, :start]])
      zero = marks { |plot| axes_of_categories(plot).bar(%w[a], [0], show_values: true) }
      expect(named(zero, "bar-value").map { |mark| mark[:y] }).to eq([313])
    end

    def axes_of_categories(plot) = plot.tap { plot.y_axis(min: 0, max: 10) }

    it "makes room on the axis, but not more than the half of a small chart" do
      drawn = scene(width: 240) { |plot| plot.x_axis(format: ->(_value) { "M" * 17 }).then { plot.bar(%w[a], [110], horizontal: true, show_values: true) } }
      bar = named(drawn.marks, "bar-mark").first
      expect((bar[:width] / (drawn.clip[2] - drawn.clip[0])).round(6)).to eq(110 / 200.0)
    end
  end

  it "centers the error bar of each horizontal bar, with caps of two to six pixels" do
    [1, 4, 9].each do |categories|
      drawn = scene do |plot|
        plot.x_axis(min: 0, max: 10)
        3.times { plot.bar(Array.new(categories, &:to_s), [5] * categories, horizontal: true, error: 1) }
      end
      bars = named(drawn.marks, "bar-mark")
      lines = named(drawn.marks, "error-bar").each_slice(3)
      expect(lines.map { |line, cap, _| [line[:points][0][1], cap[:points][1][1] - cap[:points][0][1]].map { |value| value.round(6) } }).to eq(
        bars.map { |bar| [bar[:y] + (bar[:height] / 2), (bar[:height] / 4).clamp(2, 6) * 2].map { |value| value.round(6) } }
      )
    end
  end

  it "leaves out what a logarithmic axis cannot show" do
    bins = marks { |plot| plot.y_axis(scale: :log).then { plot.histogram([1, 1, 5], bins: [0, 2, 4, 6]) } }
    expect(named(bins, "histogram-mark").length).to eq(2)
    edges = marks { |plot| plot.x_axis(scale: :log).then { plot.histogram([1, 3], bins: [0, 2, 4]) } }
    expect(named(edges, "histogram-mark").length).to eq(1)
    log = lambda do |values, horizontal|
      result = nil
      expect { result = named(marks { |plot| plot.public_send(horizontal ? :x_axis : :y_axis, scale: :log).then { plot.bar(%w[a b], values, horizontal:) } }, "bar-mark") }.to(
        values.all?(&:positive?) ? output("").to_stderr : output("Inkplot ignores zero and negative values on a log axis.\n").to_stderr
      )
      result
    end
    [true, false].each do |horizontal|
      expect(log.call([10, 0], horizontal).length).to eq(1)
      # The axis starts one power of ten below the lowest value.
      sizes = log.call([10, 100], horizontal).map { |bar| bar[horizontal ? :width : :height] }
      expect((sizes[1] / sizes[0]).round(2)).to eq(2)
      expect(log.call([0, 0], horizontal)).to eq([])
    end
  end

  it "draws nothing at places outside of the plot" do
    drawn = marks do |plot|
      axes(plot)
      plot.scatter([-0.2, 5, 10.2], [5, 5, 5], error: 1, label: nil)
      plot.annotate(nil, 5, "nowhere")
      plot.hspan(-5..5)
    end
    expect(named(drawn, "error-bar").length).to eq(3)
    expect(named(drawn, "series-point").map { |mark| mark[:cx] }).to eq([342])
    expect(texts(drawn)).to eq([])
    expect(named(drawn, "span").first[:points].map(&:last)).to eq([168, 168, 318, 318])
  end

  it "breaks areas at gaps, and stacked ones have none without values" do
    area = marks { |plot| axes(plot).then { plot.area([0, 1, 2, 3], [1, nil, 2, 3]) } }
    expect(area.map { |mark| mark[:class] }).to eq(%w[lone-point mark-area series-area-line])
    expect(area.map { |mark| mark.values_at(:r, :width) }).to eq([[3, nil], [nil, nil], [nil, 2]])
    empty = marks { |plot| axes(plot).then { plot.area([], [], stacked: true).area([1, 2], [3, nil], stacked: true) } }
    expect(named(empty, "mark-area").map { |mark| mark[:points].map { |_, y| y.round } }).to eq([[318, 318, 318, 318], [228, 318, 318, 318]])
    single = marks { |plot| axes(plot).then { plot.area([1], [3], stacked: true) } }
    expect(single.map { |mark| mark.values_at(:class, :r) }).to eq([["lone-point", 3]])
    expect(marks { |plot| axes(plot).then { plot.area([], [], stacked: true).line([1]) } }.length).to eq(1)
  end

  it "draws steps two pixels wide, trends too, and points of one size with their radius" do
    step = marks { |plot| axes(plot).then { plot.step([0, 1, 2, 3], [1, nil, 2, 3], points: true) } }
    expect(step.map { |mark| mark.values_at(:class, :r, :width) }).to eq([["lone-point", 3, nil], ["mark-line", nil, 2], ["line-point", 3, nil], ["line-point", 3, nil]])
    points = marks { |plot| axes(plot).then { plot.scatter([1, 2, 3], [1, 2, 4], size: 7, trend: true) } }
    expect(points.map { |mark| mark.values_at(:class, :r, :width) }).to eq(([["series-point", 4, nil]] * 3) + [["trend-line", nil, 2]])
    expect(points.last[:title]).to eq("Trend (R² 0.96)")
  end

  it "gives a band the color of the next mark that is none, unless it has its own" do
    colors = marks { |plot| 2.times { plot.band([1, 2], [1, 1], [2, 2]) }.then { plot.band([1, 2], [1, 1], [2, 2], color: "red").line([1, 2]).line([2, 3]).band([1, 2], [1, 1], [2, 2]) } }
    expect(colors.map { |mark| mark[:fill] || mark[:stroke] }).to eq(["#0072B2", "#0072B2", "red", "#0072B2", "#E69F00", "#009E73"])
  end

  it "counts a missing value of a stack as nothing" do
    heights = lambda do |*values|
      bars = named(marks { |plot| values.each { |value| plot.bar(%w[a b], [value, nil], stacked: true) } }, "bar-mark")
      bars.sum { |bar| bar[:height] }.round
    end
    expect([heights.call(10, nil), heights.call(-10, nil)]).to eq([300, 300])
    # The stacks reach from -3 to 20.5 and back, so the axes end at 30.
    expect([heights.call(12.5, 8, -3), heights.call(-12.5, -8, 3)]).to eq([(300 * 23.5 / 40).round] * 2)
  end

  describe "a note" do
    place = nil
    before do
      place = lambda do |x, y, text = "abcd", dot: false, **options|
        drawn = marks do |plot|
          axes(plot)
          plot.scatter([dot ? x : 1], [dot ? y : 1])
          plot.annotate(x, y, text, **options)
        end
        texts(drawn).first.values_at(:x, :y, :anchor)
      end
    end

    it "stands at its position, or beside the point there" do
      expect([place.call(5, 5), place.call(5, 5, anchor: :middle), place.call(5, 5, anchor: :end)]).to eq([[342, 168, :start], [342, 168, :middle], [342, 168, :end]])
      expect([place.call(5, 5, dot: true), place.call(5, 5, dot: true, anchor: :middle), place.call(5, 5, dot: true, anchor: :end)]).to eq(
        [[350, 172, :start], [342, 160, :middle], [334, 172, :end]]
      )
    end

    it "moves to where the plot has room for it" do
      expect([place.call(9.9, 5), place.call(0.1, 5, anchor: :end)]).to eq([[636, 168, :end], [48, 168, :start]])
      expect([place.call(9.9, 5, anchor: :middle), place.call(0.1, 5, anchor: :middle)]).to eq([[(642 - (4 * 6.38 / 2)).round(2), 168, :middle], [(42 + (4 * 6.38 / 2)).round(2), 168, :middle]])
      expect([place.call(5, 5, "M" * 90), place.call(5, 5, "M" * 99)].map(&:first)).to eq([(642 - (90 * 6.38)).round(2), 42])
      expect([10, 9.7, 9.73, 5].map { |y| place.call(5, y, anchor: :middle)[1] }).to eq([27, 27, 35.1, 168])
      expect([place.call(5, 10, dot: true, anchor: :middle), place.call(5, 10), place.call(5, 0)].map { |at| at[1] }).to eq([35, 27, 315])
    end

    it "keeps a place outside of the plot" do
      expect([place.call(12, 5), place.call(5, 12), place.call(12, 5, anchor: :middle)]).to eq([[762, 168, :start], [342, -42, :start], [762, 168, :middle]])
    end
  end

  it "counts a value on the last border in the last bin" do
    counts = Inkplot::Builder.new.histogram([0, 1, 2, 2], bins: [0, 1, 2]).series.first.points.map { |point| point[:y] }
    expect(counts).to eq([1, 3])
  end

  it "needs both names for the columns of a heatmap" do
    expect { Inkplot.heatmap([{ a: 1, v: 2 }], x: :a, value: :v).to_svg }.to raise_error(ArgumentError, /heatmap needs a hash of rows/)
  end

  it "has one tick for each power on a logarithmic axis on both sides of one" do
    expect(Inkplot::Ticks.log(0.001, 1000)).to eq([0.001, 0.01, 0.1, 1.0, 10.0, 100.0, 1000.0])
  end

  it "writes shares along the bars, whichever way they go" do
    vertical, horizontal = [false, true].map do |flat|
      labels = scene { |plot| [1, 3].each { |value| plot.bar([2020, 2021], [value, value], stacked: :percent, horizontal: flat) } }.elements
      texts(labels).group_by { |text| text[:anchor] }.transform_values { |list| list.map { |text| text[:text] } }
    end
    expect(vertical[:middle]).to eq(%w[2020 2021])
    expect(vertical[:end]).to include("0%", "100%")
    expect(horizontal[:middle]).to include("0%", "100%")
    expect(horizontal[:end]).to eq(%w[2020 2021])
  end

  it "makes room for stacked bars on the right axis" do
    bars = named(marks { |plot| [30, 40].each { |value| plot.bar(%w[a], [value], stacked: true, axis: :y2) }.then { plot.line(%w[a], [1]) } }, "bar-mark")
    expect(bars.map { |bar| bar[:y] }.min).to be >= 18
    expect((bars[0][:height] / bars[1][:height]).round(2)).to eq(0.75)
  end

  it "gives a band the color of the next line, also when the line has its own" do
    colors = [nil, "#FF0000"].map do |color|
      marks { |plot| plot.band([0, 1], [0, 1], [2, 3]).line([1, 2], color:).line([3, 4]) }.map { |mark| mark[:fill] || mark[:stroke] }
    end
    first, second = Inkplot::Theme::PALETTE
    expect(colors).to eq([[first, first, second], ["#FF0000", "#FF0000", second]])
  end

  it "writes the text of a dot below it when there is no room above" do
    top, middle = [9.9, 5].map do |value|
      marks do |plot|
        axes(plot)
        plot.scatter([5], [value]).annotate(5, value, "here", anchor: :middle)
      end.then { |list| texts(list).first[:y] - list.find { |mark| mark[:type] == :circle }[:cy] }
    end
    expect([top, middle].map { |distance| distance.round(2) }).to eq([17, -8])
  end

  it "keeps both ends, the lowest, and the highest point of a steep line" do
    line = marks do |plot|
      axes(plot)
      plot.line([0, 0, 0, 0, 0, 0, 0, 10], [5, 1, 9, 3, 4, 5, 6, 0])
    end.find { |mark| mark[:points] }
    expect(line[:points].map { |_, y| ((318 - y) / 30).round(2) }).to eq([5, 1, 9, 6, 0])
  end

  it "rounds half a percent of a pie up" do
    titles = Inkplot.pie({ "a" => 1, "b" => 199 }).to_svg.scan(/<title>([^<]*)/).flatten
    expect(titles).to eq(["a: 1 (1%)", "b: 199 (100%)"])
    expect(Inkplot.pie({ "a" => 1, "b" => 200 }).to_svg).to include("a: 1 (&lt;1%)")
  end

  it "warns about colors that come again from the ninth series on" do
    draw = ->(count) { scene { |plot| count.times { |index| plot.line([index, 1]) } } }
    expect { draw.call(8) }.not_to output.to_stderr
    expect { draw.call(9) }.to output(/cycles its eight-color palette/).to_stderr
  end
end
