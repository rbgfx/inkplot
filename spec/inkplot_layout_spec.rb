# frozen_string_literal: true

RSpec.describe "The layout of Inkplot charts" do
  # Without a font, a letter is 0.58 of its size wide, so 6.38 pixels in the labels of the y axis and 5.8 in those of the x axis.
  def scene(width: 640, height: 360, title: nil, &)
    Inkplot.plot(title:, &).scene(width:, height:)
  end

  def margins(width: 640, height: 360, **, &)
    left, top, right, bottom = scene(width:, height:, **, &).clip
    [left, top, width - right, height - bottom]
  end

  def letters(count) = ->(_value) { "M" * count }

  it "leaves room for the ticks, the title, and the names of the axes" do
    line = ->(plot) { plot.line([1, 2, 3]) }
    expect(margins(&line)).to eq([42, 18, 18, 34])
    expect(margins(title: "Title", &line)).to eq([42, 40, 18, 34])
    expect(margins { |plot| plot.x_axis(label: "x").then { line.call(plot) } }).to eq([42, 18, 18, 54])
    expect(margins { |plot| plot.y_axis(label: "y").then { line.call(plot) } }).to eq([60, 18, 18, 34])
    # Ten letters take 64 pixels and the gap 14 more. The labels take up to 40 % of the width, or 120 pixels.
    ticks = ->(count) { ->(plot) { plot.y_axis(format: letters(count)).then { line.call(plot) } } }
    expect(margins(&ticks.call(10)).first).to eq(78)
    expect(margins(&ticks.call(60)).first).to eq(256)
    expect(margins(width: 200, &ticks.call(60)).first).to eq(120)
  end

  it "leaves room for the right axis and a legend beside the plot" do
    right = lambda do |width: 640, label: nil, count: 10, names: [nil, nil], **legend|
      margins(width:) do |plot|
        plot.y2_axis(label:, format: letters(count))
        plot.legend(**legend) if legend.any?
        plot.line([1, 2, 3], label: names[0])
        plot.line([1, 2, 3], label: names[1], axis: :y2)
      end[2]
    end
    expect(right.call).to eq(78)
    expect(right.call(label: "right")).to eq(96)
    expect(right.call(count: 0)).to eq(18)
    # 40 % of 640 pixels fit 40 letters, or 37 and an ellipsis.
    expect(right.call(count: 60)).to eq((40 * 6.38).ceil + 14)
    # Four letters, the swatch, and the gaps need 26 + 30 + 18 pixels.
    expect(right.call(names: %w[abcd ab])).to eq(78 + 74)
    expect(right.call(names: %w[abcd ab], position: :top)).to eq(78)
    expect(right.call(names: ["abcd", nil])).to eq(78)
  end

  it "puts ticks, names, and lines at fixed distances from the plot" do
    drawn = scene(title: "Title") do |plot|
      plot.x_axis(label: "across")
      plot.y_axis(label: "up", min: 0, max: 10)
      plot.y2_axis(label: "right", min: 0, max: 100)
      plot.bar(%w[a b], [5, 10])
      plot.line(%w[a b], [50, 100], axis: :y2)
    end
    # "100" has 20 pixels, so the right axis needs 20 + 32. The plot is 528 pixels wide and 266 high.
    expect(drawn.clip).to eq([60, 40, 588, 306])
    texts = drawn.elements.select { |element| element[:type] == :text }.to_h { |text| [text[:text], text.values_at(:x, :y, :anchor, :size, :rotate)] }
    expect(texts).to include(
      "Title" => [320, 22, :middle, 15, nil], "across" => [324, 355, :middle, 11, nil], "up" => [14, 180, :middle, 11, -90],
      "right" => [636, 180, :middle, 11, -90], "a" => [192, 324, :middle, 10, nil], "b" => [456, 324, :middle, 10, nil],
      "0" => [596, 310, :start, 11, nil], "10" => [52, 44, :end, 11, nil], "100" => [596, 44, :start, 11, nil]
    )
    lines = drawn.elements.select { |element| element[:type] == :line }.group_by { |line| line[:class] }.transform_values { |group| group.map { |line| line[:points] } }
    expect(lines["axis-line"]).to eq([[[60, 40], [60, 306], [588, 306]], [[588, 40], [588, 306]]])
    expect(lines["axis-tick"].values_at(0, -1)).to eq([[[588, 306], [592, 306]], [[588, 40], [592, 40]]])
    expect(lines["grid-line"].values_at(0, -1)).to eq([[[60, 306], [588, 306]], [[456, 40], [456, 306]]])
  end

  it "turns the labels of the x axis when they are wider than their part of it" do
    turned = lambda do |count, height: 360, names: %w[a b c d e f g h i j]|
      drawn = scene(height:) { |plot| plot.x_axis(format: letters(count)).then { plot.bar(names, [1] * names.length) } }
      labels = drawn.elements.select { |element| element[:type] == :text && element[:size] == 10 }
      [labels.length, labels.first[:rotate], height - drawn.clip[3], labels.first[:text].length]
    end
    # A tenth of the 580 pixels is 58, for nine letters of 5.8 pixels and a gap of four.
    expect(turned.call(9)).to eq([10, nil, 34, 9])
    # Ten letters of 58 pixels reach 58 * 0.707 = 41.01 pixels down.
    expect(turned.call(10)).to eq([10, -45, 34 + 42, 10])
    # Half of the height of 180 pixels is 90, so 64 pixels down.
    expect(turned.call(60, height: 180).first(3)).to eq([10, -45, 34 + 64])
    # A low chart leaves labels out instead.
    expect(turned.call(10, height: 179)).to eq([5, nil, 34, 10])
  end

  it "accepts colors with three or four channels from 0 to 255 only" do
    color = ->(value) { Inkplot.line([1, 2], color: value).to_svg[/class="mark-line"[^>]* stroke="([^"]*)"/, 1] }
    expect([[0, 1, 255], [0, 1, 255, 0]].map(&color)).to eq(["#0001FF", "#0001FF00"])
    [[1, 2], [1, 2, 3, 4, 5], [-1, 0, 0], [0, 0, 256], [0, 0, 1.5]].each { |value| expect { color.call(value) }.to raise_error(ArgumentError, /CSS color name/) }
  end

  it "rejects spans without an end on both axes" do
    %i[hspan vspan].each do |name|
      [5, nil..nil, "a"].each { |range| expect { Inkplot.plot { |plot| plot.public_send(name, range) } }.to raise_error(ArgumentError, "a span needs a range with at least one end, such as 40..60 or 95..") }
    end
  end

  it "turns the right axis around" do
    ticks = lambda do |reverse|
      drawn = scene { |plot| plot.y2_axis(reverse:).then { plot.line([1, 2]).then { plot.line([0, 10], axis: :y2) } } }
      drawn.elements.select { |element| element[:anchor] == :start }.sort_by { |element| element[:y] }.map { |element| element[:text] }
    end
    expect(ticks.call(true)).to eq(ticks.call(false).reverse)
    expect(ticks.call(true).values_at(0, -1)).to eq(%w[0 10])
  end

  it "writes shares below half a percent as less than one" do
    titles = Inkplot.bar([%w[a x], %w[a y]].zip([1, 199]).map { |(day, kind), count| { day:, kind:, count: } }, x: :day, y: :count, color: :kind, stacked: :percent).scene(width: 640, height: 360).marks.map { |mark| mark[:title] }
    expect(titles).to eq(["x\na: 1 (1%)", "y\na: 199 (100%)"])
    expect(Inkplot.bar([{ day: "a", kind: "x", count: 1 }, { day: "a", kind: "y", count: 200 }], x: :day, y: :count, color: :kind, stacked: :percent).to_svg).to include("a: 1 (&lt;1%)")
  end

  it "places the name of a span in its upper corner" do
    marks = scene do |plot|
      plot.y_axis(min: 0, max: 10)
      plot.line([0, 10], [0, 10])
      plot.hspan(2..5, label: "level")
      plot.vspan(5..10, label: "time")
    end.marks
    # The plot reaches from 42 to 622 and from 18 to 326.
    expect(marks.select { |mark| mark[:type] == :text }.map { |mark| mark.values_at(:text, :x, :y, :anchor, :size) }).to eq([["level", 618, 184, :end, 11], ["time", 336, 30, :start, 11]])
    expect(marks.first(2).map { |mark| [mark[:points].transpose.map(&:minmax), mark[:opacity]] }).to eq([[[[42, 622], [172.0, 264.4]], 0.15], [[[332.0, 622], [18, 326]], 0.15]])
  end

  # The labels of the ticks on one side of the plot, from the lowest value on.
  def tick_texts(axis, &)
    drawn = scene(&)
    ticks = drawn.elements.select { |element| element[:type] == :text && (axis == :x ? element[:size] == 10 : element[:anchor] == { y: :end, y2: :start }[axis]) }
    ticks.sort_by { |tick| axis == :x ? tick[:x] : -tick[:y] }.map { |tick| tick[:text] }
  end

  it "extends an axis when the value of a bar needs the room" do
    # 18 of 270 pixels are for the text above a bar, so it fits up to 10 / (1 + 18 / 270) = 9.375.
    highest = lambda do |value, axis|
      tick_texts(axis) do |plot|
        plot.line(["a"], [value]) if axis == :y2
        plot.bar(["a"], [value], show_values: true, axis:)
      end
    end
    %i[y y2].each { |axis| expect([9.374, 9.376].map { |value| highest.call(value, axis).last }).to eq(%w[10 15]) }
    expect([-9.374, -9.376].map { |value| highest.call(value, :y).first }).to eq(%w[-10 -15])
    # A text of five letters takes 5 * 6.38 + 10 of 500 pixels beside a bar, so it fits up to 9.2268.
    ticks = lambda do |value|
      tick_texts(:x) { |plot| plot.x_axis(format: letters(5)).then { plot.bar(["a"], [value], show_values: true, horizontal: true) } }.length
    end
    # Steps of five up to 10 or 15.
    expect([9.226, 9.2275].map(&ticks)).to eq([3, 4])
  end

  it "adds up stacked bars only, and leaves other marks beside shares as they are" do
    longest = ->(**options) { tick_texts(:x) { |plot| [3, 4].each { |value| plot.bar(["a"], [value], horizontal: true, **options) } }.last }
    expect([longest.call, longest.call(stacked: true)]).to eq(%w[4 8])
    # 3.3 / 8.7 + 5.4 / 8.7 is a little more than one.
    expect(tick_texts(:y) { |plot| [3.3, 5.4].each { |value| plot.bar(["a"], [value], stacked: :percent) } }.last).to eq("100%")
    drawn = scene do |plot|
      plot.bar(%w[a b], [1, 2], stacked: :percent)
      plot.line(%w[a b], [0.25, 0.5])
    end
    height = drawn.clip[3] - drawn.clip[1]
    line = drawn.marks.find { |mark| mark[:class] == "mark-line" }
    expect(line[:points].map { |_, y| (drawn.clip[3] - y) / height }).to eq([0.25, 0.5])
  end

  it "leaves room for the last label of the x axis, also when the axis goes on behind it" do
    right = ->(**options) { margins { |plot| plot.x_axis(format: letters(20), **options).then { plot.line([0, 10], [1, 2]) } }[2] }
    # Half of 116 pixels and four more. The axis ends a 21st of 598 pixels behind the last tick, which moves with the margin.
    expect(right.call(min: 0, max: 10)).to eq(62)
    expect(right.call(min: 0, max: 10.5)).to eq(((62 - (598 / 21.0)) * 21 / 20).ceil)
    expect(right.call(min: -0.5, max: 10, reverse: true)).to eq(((62 - (598 / 21.0)) * 21 / 20).ceil)
  end

  it "draws spans from the edge of a logarithmic axis, but not beside the categories" do
    spans = lambda do |&block|
      drawn = scene(&block)
      drawn.marks.select { |mark| mark[:class] == "span" }.map { |mark| mark[:points].transpose.map(&:minmax).flatten.map(&:round) }
    end
    logarithmic = spans.call do |plot|
      plot.y_axis(scale: :log, min: 1, max: 100)
      plot.line([1, 100])
      plot.hspan(0..10)
    end
    expect(logarithmic).to eq([[42, 622, 172, 326]])
    categories = spans.call do |plot|
      plot.bar(%w[a b], [1, 2])
      plot.vspan("a".."a")
      plot.vspan(1..2)
      plot.vspan("c"..)
    end
    expect(categories).to eq([[42, 332, 18, 326]])
  end

  it "keeps the rows of a heatmap when a rule names another place" do
    rows = tick_texts(:y) do |plot|
      plot.heatmap({ "a" => { "x" => 1 }, "b" => { "x" => 2 } })
      plot.hline(5)
    end
    expect(rows).to contain_exactly("a", "b")
  end

  it "rejects bars beside a histogram on the other axis" do
    expect do
      scene do |plot|
        plot.histogram([1, 2])
        plot.bar([1, 2], [1, 2], axis: :y2)
      end
    end.to raise_error(ArgumentError, /histogram cannot share/)
  end

  it "puts a pie and the list of its slices in the middle" do
    shares = { "a" => 25, "bcd" => 75 }
    # The longest name, "bcd (75%)", takes 58 pixels, and its color 22 more. 18 pixels are free at each side and in between.
    pie = Inkplot.pie(shares).scene(width: 640, height: 360)
    center = [((640 - 80 - 18 - 324) / 2) + 162, 180]
    points = pie.marks.select { |mark| mark[:class] == "pie-slice" }.map { |mark| mark[:points] }
    expect(points[0][0]).to match([be_within(1e-9).of(center[0]), be_within(1e-9).of(18)])
    expect(points[0][-2]).to match([be_within(1e-9).of(center[0] + 162), be_within(1e-9).of(180)])
    points.each do |arc|
      expect(arc.pop).to eq(center)
      expect(arc).to all(satisfy { |x, y| (Math.hypot(x - center[0], y - 180) - 162).abs < 1e-9 })
      # Steps of two degrees look round.
      expect(arc.each_cons(2).map { |(x0, y0), (x1, y1)| Math.hypot(x1 - x0, y1 - y0) }.max).to be <= (2 * 162 * Math.sin(Math::PI / 180)) + 1e-9
    end
    left = center[0] + 162 + 18
    expect(pie.clip).to eq([0, 0, 640, 360])
    expect(pie.elements.map { |element| element.values_at(:type, :x, :y, :width, :height, :text, :size) }).to eq([
                                                                                                                   [:rect, 0, 0, 640, 360, nil, nil],
                                                                                                                   [:rect, left, 165, 12, 12, nil, nil], [:text, left + 20, 175, nil, nil, "a (25%)", 11],
                                                                                                                   [:rect, left, 183, 12, 12, nil, nil], [:text, left + 20, 193, nil, nil, "bcd (75%)", 11]
                                                                                                                 ])

    # A list takes up to half of the width, and a title 22 pixels of the height.
    narrow = Inkplot.pie({ "a" * 40 => 1 }, title: "b" * 40).scene(width: "240", height: "160")
    expect(narrow.marks[0][:points][0]).to match([be_within(1e-9).of(18 + 22), be_within(1e-9).of(40 + 51 - 22)])
    # 120 pixels fit 18 letters of 6.38, and 200 pixels fit 22 letters of 8.7.
    expect(narrow.elements.filter_map { |element| element[:text] }).to eq(["#{"b" * 19}...", "#{"a" * 15}..."])
    expect(narrow.elements.select { |element| element[:text] }.map { |text| text.values_at(:x, :y, :size) }).to eq([[120, 22, 15], [18 + 44 + 18 + 20, 95, 11]])
  end

  it "refuses pies without room for the slices" do
    pie = ->(count, width, height) { Inkplot.pie(Array.new(count) { |index| ["abc"[index % 3], 1] }).scene(width:, height:) }
    # "a (50%)" needs 45 pixels, its color 22, and the smallest pie 20 with 18 at each side.
    [[2, 141, 200], [3, 200, 100], [4, 200, 108]].each { |arguments| expect { pie.call(*arguments) }.not_to raise_error }
    [[2, 140, 200], [2, 120, 200], [4, 200, 107]].each { |arguments| expect { pie.call(*arguments) }.to raise_error(ArgumentError, /too small for the slices/) }
    [[1, 119, 200], [1, 200, 99]].each { |arguments| expect { pie.call(*arguments) }.to raise_error(ArgumentError, /at least 120×100/) }
  end

  it "separates the slices of a pie that are wider than the gap" do
    gaps = ->(shares) { Inkplot.pie(shares.each_with_index.map { |share, index| [index, share] }).scene(width: 640, height: 360).marks.count { |mark| mark[:class] == "pie-gap" } }
    # The circle has a length of 1018 pixels, so 39 of 10,000 parts have less than four of them, and 40 have more.
    expect(gaps.call([4000, 39, 5921, 40])).to eq(2)
    expect(gaps.call([4000, 48, 5912, 40])).to eq(4)
  end

  it "warns about more slices than colors" do
    expect { Inkplot.pie([1] * 8) }.not_to output.to_stderr
    expect { Inkplot.pie([1] * 9) }.to output(/eight slices/).to_stderr
  end

  it "takes the size and the theme of every kind of chart" do
    charts = [Inkplot.histogram([1, 2], width: 300, height: 200, theme: :dark), Inkplot.bar([1, 2], width: 300, height: 200, theme: :dark), Inkplot.pie([1, 2], width: 300, height: 200, theme: :dark)]
    drawn = charts.map { |chart| chart.scene(width: chart.width, height: chart.height) }
    expect(drawn.map { |scene| [scene.width, scene.height] }.uniq).to eq([[300, 200]])
    expect(drawn.map(&:background).uniq).to eq([Inkplot.line([1, 2], theme: :dark).scene(width: 300, height: 200).background])
    expect(drawn[0].background).not_to eq(Inkplot.histogram([1, 2]).scene(width: 300, height: 200).background)
  end
end
