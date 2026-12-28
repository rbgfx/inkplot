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
end
