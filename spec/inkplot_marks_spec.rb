# frozen_string_literal: true

RSpec.describe "The marks of Inkplot charts" do
  # The plot reaches from 42 to 642 and from 18 to 318, so one of ten units is 60 pixels wide or 30 high.
  def marks(**options, &)
    Inkplot.plot(&).scene(width: 660, height: 352, **options).marks.map do |mark|
      mark.to_h { |key, value| [key, round(value)] }
    end
  end

  def round(value)
    case value
    when Float then value.round(2)
    when Array then value.map { |item| round(item) }
    else value
    end
  end

  def boxes(list, name = "bar-mark") = list.select { |mark| mark[:class] == name }.map { |mark| mark.values_at(:x, :y, :width, :height) }
  def points(list, name) = list.select { |mark| mark[:class] == name }.map { |mark| mark[:points] }
  def texts(list) = list.select { |mark| mark[:type] == :text }.map { |mark| mark.values_at(:text, :x, :y, :anchor) }

  def axes(plot, low = 0, high = 10)
    plot.y_axis(min: low, max: high)
    plot
  end

  it "draws bars in the middle of their categories, side by side or on top of each other" do
    # Two categories have 300 pixels each, with centers at 192 and 492.
    one = marks { |plot| axes(plot, -5, 5).bar(%w[a b], [3, -2]) }
    expect(boxes(one)).to eq([[69, 78, 245, 90], [369, 168, 245, 60]])
    two = marks { |plot| 2.times { axes(plot).bar(%w[a b], [5, 10]) } }
    expect(boxes(two)).to eq([[69, 168, 122, 150], [369, 18, 122, 300], [192, 168, 122, 150], [492, 18, 122, 300]])
    stacked = marks { |plot| [[2, -1], [3, -2]].each { |values| axes(plot, -5, 5).bar(%w[a b], values, stacked: true) } }
    expect(boxes(stacked)).to eq([[75, 108, 233, 60], [375, 168, 233, 30], [75, 18, 233, 90], [375, 198, 233, 60]])
    # The bars of many categories are at least one pixel wide.
    expect(boxes(marks { |plot| axes(plot).bar((1..600).map(&:to_s), [5] * 600) }).map { |box| box[2] }.uniq).to eq([1])
  end

  it "draws horizontal bars from the first row at the bottom" do
    across = ->(plot, low, high) { plot.x_axis(min: low, max: high).then { plot } }
    one = marks { |plot| across.call(plot, -5, 5).bar(%w[a b], [3, -2], horizontal: true) }
    expect(boxes(one)).to eq([[342, 189, 180, 108], [222, 39, 120, 108]])
    two = marks { |plot| 2.times { across.call(plot, 0, 10).bar(%w[a b], [5, 10], horizontal: true) } }
    expect(boxes(two)).to eq([[42, 189, 300, 54], [42, 39, 600, 54], [42, 243, 300, 54], [42, 93, 600, 54]])
    stacked = marks { |plot| [[2, -1], [3, -2]].each { |values| across.call(plot, -5, 5).bar(%w[a b], values, horizontal: true, stacked: true) } }
    expect(boxes(stacked)).to eq([[342, 189, 120, 108], [282, 39, 60, 108], [462, 189, 180, 108], [162, 39, 120, 108]])
  end

  it "writes the values of bars five pixels beyond their ends, or inside at the edge of the plot" do
    values = ->(numbers, **options) { texts(marks { |plot| axes(plot, -5, 5).bar(%w[a b], numbers, show_values: true, **options) }) }
    expect(values.call([3, -2])).to eq([["3", 191.5, 73, :middle], ["-2", 491.5, 241, :middle]])
    # The text needs 14 pixels above a bar, and 16 below it.
    expect(values.call([4.53, -4.46])).to eq([["4.53", 191.5, 27.1, :middle], ["-4.46", 491.5, 314.8, :middle]])
    expect(values.call([4.54, -4.47])).to eq([["4.54", 191.5, 43.8, :middle], ["-4.47", 491.5, 298.1, :middle]])
    expect(values.call([3, -2], stacked: true)).to eq([["3", 191.5, 127, :middle], ["-2", 491.5, 202, :middle]])
    # A part of a stack needs 13 pixels for its text.
    expect(values.call([0.44, -0.43], stacked: true).map(&:first)).to eq(["0.44"])

    across = lambda do |numbers|
      texts(marks { |plot| plot.x_axis(min: -5, max: 5).then { plot.bar(%w[a b], numbers, horizontal: true, show_values: true) } })
    end
    expect(across.call([3, -2])).to eq([["3", 527, 247, :start], ["-2", 217, 97, :end]])
    # "4.8" has 19.14 pixels, but only 12 are left.
    expect(across.call([4.8, -4.8])).to eq([["4.8", 625, 247, :end], ["-4.8", 59, 97, :start]])
  end

  it "draws error bars with caps of up to six pixels on both sides" do
    expected = lambda do |x, cap|
      [[[x, 138], [x, 198]], [[x - cap, 198], [x + cap, 198]], [[x - cap, 138], [x + cap, 138]]].map { |points| round(points) }
    end
    expect(points(marks { |plot| axes(plot).bar(%w[a b], [5, nil], error: 1) }, "error-bar")).to eq(expected.call(191.5, 6))
    narrow = points(marks { |plot| axes(plot).bar((1..100).map(&:to_s), [5, *[nil] * 99], error: 1) }, "error-bar")
    expect(narrow.map { |ends| ends.map(&:first) }).to eq([[44.5, 44.5], [42.5, 46.5], [42.5, 46.5]])
    line = marks { |plot| plot.x_axis(min: 0, max: 10).then { axes(plot).scatter([5], [5], error: 1) } }
    expect(points(line, "error-bar")).to eq(expected.call(342, 4))
    expect(line.select { |mark| mark[:class] == "error-bar" }.map { |mark| mark[:width] }).to eq([1.5] * 3)
    across = marks { |plot| plot.x_axis(min: 0, max: 10).then { plot.bar(%w[a b], [5, nil], error: 1, horizontal: true) } }
    expect(points(across, "error-bar")).to eq([[[282, 243], [402, 243]], [[282, 237], [282, 249]], [[402, 237], [402, 249]]])
  end

  it "draws the bins of a histogram between their edges" do
    bins = marks do |plot|
      plot.x_axis(min: 0, max: 5)
      axes(plot).histogram([0, 0, 1, 3, 4], bins: [0, 2, 4])
    end
    expect(boxes(bins, "histogram-mark")).to eq([[42, 228, 240, 90], [282, 258, 240, 60]])
  end

  it "draws a box between the quartiles with a line at the median and caps at the whiskers" do
    # One unit has ten pixels. The quartiles of 1 to 8 and 30 are 3 and 7, and the median is 5.
    values = [*1..8, 30]
    drawn = marks { |plot| axes(plot, 0, 30).box({ "a" => values, "b" => [nil] }) }
    expect(points(drawn, "box-mark")).to eq([[[192, 288], [228, 288], [228, 248], [156, 248], [156, 288], [192, 288]]])
    expect(points(drawn, "box-outline")).to eq(points(drawn, "box-mark"))
    expect(points(drawn, "box-median")).to eq([[[156, 268], [228, 268]]])
    expect(points(drawn, "box-whisker")).to eq([[[192, 288], [192, 308]], [[174, 308], [210, 308]], [[192, 238], [192, 248]], [[174, 238], [210, 238]]])
    expect(drawn.select { |mark| mark[:type] == :circle }.map { |mark| mark.values_at(:cx, :cy, :r, :stroke_width) }).to eq([[192, 18, 3, 1]])
    expect(drawn.map { |mark| mark.values_at(:width, :opacity) }.uniq).to eq([[1.5, nil], [nil, 0.28], [3, nil], [nil, nil]])

    # Three boxes in a category are 300 * 0.82 / 3 = 82 pixels apart, and 0.7 of that wide.
    several = marks { |plot| 3.times { axes(plot, 0, 30).box({ "a" => values, "b" => [nil] }) } }
    expect(points(several, "box-median").map { |ends| ends.map(&:first) }).to eq([[81.3, 138.7], [163.3, 220.7], [245.3, 302.7]])
    across = marks { |plot| plot.x_axis(min: 0, max: 30).then { plot.box({ "a" => values, "b" => [nil] }, horizontal: true) } }
    expect(points(across, "box-median")).to eq([[[142, 207], [142, 279]]])
  end

  it "draws lines, steps, areas, and points at their values" do
    draw = ->(name, *values, **options) { marks { |plot| plot.x_axis(min: 0, max: 10).then { axes(plot).public_send(name, [0, 5, 10], *values, **options) } } }
    line = [[42, 288], [342, 168], [642, 258]]
    expect(draw.call(:line, [1, 5, 2]).map { |mark| mark.values_at(:points, :width) }).to eq([[line, 2]])
    expect(draw.call(:line, [1, 5, 2], width: 5).map { |mark| mark[:width] }).to eq([5])
    expect(points(draw.call(:step, [1, 5, 2]), "mark-line")).to eq([[[42, 288], [342, 288], [342, 168], [642, 168], [642, 258]]])
    area = draw.call(:area, [1, 5, 2])
    expect(area.map { |mark| mark.values_at(:points, :opacity, :width) }).to eq([[[[42, 318], *line, [642, 318]], 0.28, nil], [line, nil, 2]])
    layer = draw.call(:area, [1, 5, 2], stacked: true)
    expect(layer.map { |mark| mark.values_at(:points, :opacity, :width) }).to eq([[[*line, [642, 318], [342, 318], [42, 318]], 0.6, nil], [line, nil, 2]])
    band = draw.call(:band, [1, 5, 2], [2, 6, 3])
    expect(band.map { |mark| mark.values_at(:points, :opacity) }).to eq([[[[42, 258], [342, 138], [642, 228], *line.reverse], 0.22]])

    circles = ->(list) { list.select { |mark| mark[:type] == :circle }.map { |mark| mark.values_at(:cx, :cy, :r, :stroke_width) } }
    expect(circles.call(draw.call(:scatter, [1, 5, 2]))).to eq(line.map { |x, y| [x, y, 4, 1] })
    # Sizes add up to five pixels, and the border is a quarter of the radius, or one pixel.
    expect(circles.call(draw.call(:scatter, [1, 5, 2], size: [2, 3, 6], radius: 2)).map { |circle| circle.last(2) }).to eq([[2, 0.5], [3.25, 0.81], [7, 1]])
    expect(circles.call(draw.call(:line, [1, nil, 2])).map { |circle| circle[2] }).to eq([3, 3])
    expect(circles.call(draw.call(:line, [1, 5, 2], width: 3, points: true)).map { |circle| circle[2] }).to eq([4, 4, 4])
  end

  it "names rules at the right end or beside their top" do
    drawn = marks do |plot|
      plot.x_axis(min: 0, max: 10)
      axes(plot).line([0, 10], [0, 10])
      plot.hline(5, label: "level")
      plot.vline(5, label: "time")
    end
    expect(points(drawn, "rule-line")).to eq([[[42, 168], [642, 168]], [[342, 18], [342, 318]]])
    expect(texts(drawn)).to eq([["level", 638, 164, :end], ["time", 346, 30, :start]])
    expect(drawn.select { |mark| mark[:class] == "rule-line" }.map { |mark| mark[:width] }).to eq([1.5, 1.5])
  end

  it "places a legend in the corners, in the middle, or beside the plot" do
    legend = lambda do |position, mark: :line|
      scene = Inkplot.plot do |plot|
        axes(plot)
        %w[abcd ab].each { |label| mark == :band ? plot.band([0, 1], [1, 2], [2, 3], label:) : plot.line([1, 2], label:) }
        plot.legend(position:)
      end.scene(width: 660, height: 352)
      parts = (scene.marks + scene.elements).select { |part| part[:points] && part[:class].nil? }.map { |part| round(part[:points]) }
      names = (scene.marks + scene.elements).select { |part| %w[abcd ab].include?(part[:text]) }.map { |part| part.values_at(:x, :y) }
      [names, parts, points(scene.marks, "legend-background")]
    end
    # The longest name has 26 pixels, and the legend 30 more. It starts eight pixels beside the axis.
    names, swatches, (box,) = legend.call(:top_left)
    expect([names, swatches, box]).to eq([[[72, 36], [72, 54]], [[[50, 32], [66, 32]], [[50, 50], [66, 50]]], [[44, 21], [104, 21], [104, 60], [44, 60]]])
    expect(legend.call(:bottom_left).first).to eq([[72, 282], [72, 300]])
    expect(legend.call(:top).first).to eq([[336, 34], [336, 52]])
    expect(legend.call(:bottom).first).to eq([[336, 282], [336, 300]])
    # Beside the plot, which then ends at 660 - 56 - 18.
    expect(legend.call(:top_right)).to eq([[[620, 36], [620, 54]], [[[598, 32], [614, 32]], [[598, 50], [614, 50]]], []])
    expect(legend.call(:bottom_right).first).to eq([[620, 282], [620, 300]])
    expect(legend.call(:top_left, mark: :band)[1].first).to eq([[50, 27], [66, 27], [66, 37], [50, 37]])
  end

  it "draws the cells of a heatmap and a key of its colors" do
    scene = Inkplot.heatmap({ "a" => { "x" => 50, "y" => 0 }, "b" => { "x" => 25, "y" => nil } }, color: "#000000").scene(width: 660, height: 352)
    # "50" has 11.6 pixels, so the key needs 12 + 36, and a cell has (660 - 42 - 48) / 2 pixels.
    expect(scene.clip).to eq([42, 18, 612, 318])
    expect(boxes(scene.marks, "heatmap-cell").map { |box| round(box) }).to eq([[42, 18, 284, 149], [327, 18, 284, 149], [42, 168, 284, 149]])
    expect(texts(scene.marks).map { |text| round(text) }).to eq([["50", 184.5, 97, :middle], ["0", 469.5, 97, :middle], ["25", 184.5, 247, :middle]])
    # A color is mixed from 8 % of the full one for the lowest value on.
    expect(scene.marks.select { |mark| mark[:type] == :rect }.map { |mark| mark[:fill] }).to eq(%w[#000000 #EBEBEB #757575])

    key = scene.elements.select { |element| element[:class] == "heatmap-key" }
    expect(key.length).to eq(32)
    expect(key.values_at(0, -1).map { |step| step.values_at(:x, :y, :width, :height, :fill) }).to eq([[624, 18, 10, 300, "#000000"], [624, 308.625, 10, 9.375, "#EBEBEB"]])
    expect(scene.elements.last(2).map { |text| text.values_at(:text, :x, :y, :size) }).to eq([["0", 639, 318, 10], ["50", 639, 27, 10]])
    even = Inkplot.heatmap({ "a" => { "x" => 5 } }, color: "#000000").scene(width: 660, height: 352)
    expect((even.marks.first(1) + even.elements.select { |element| element[:class] == "heatmap-key" }).map { |part| part[:fill] }.uniq).to eq(["#000000"])
  end

  it "leaves no gaps between the cells of a heatmap with many columns" do
    [250, 577].each do |count|
      scene = Inkplot.heatmap({ "a" => (1..count).to_h { |column| [column, column] } }).scene(width: 660, height: 352)
      cells = boxes(scene.marks, "heatmap-cell")
      edges = [*cells.map(&:first), scene.clip[2]]
      expect(edges.first).to be_within(0.001).of(scene.clip[0])
      cells.each_with_index { |(x, _, width, _), index| expect(x + width).to be_within(0.001).of(edges[index + 1]) }
    end
  end

  it "draws a pie beside the list of its slices" do
    scene = ->(**options) { Inkplot.pie({ "a" => 3, "b" => 1 }, **options).scene(width: 400, height: 236) }
    # A name has 45 pixels, and the list 22 more. That leaves 279 by 200 pixels for the pie, in the middle of the rest.
    center = [157.5, 118]
    pie = scene.call
    slices = points(pie.marks, "pie-slice").map { |list| round(list) }
    expect(slices.map { |list| list.values_at(0, -2, -1) }).to eq([[[157.5, 18], [57.5, 118], center], [[57.5, 118], [157.5, 18], center]])
    # A slice has a corner for each two degrees.
    expect(slices.map(&:length)).to eq([135 + 2, 45 + 2])
    expect(slices.flat_map { |list| list[0...-1] }.map { |x, y| Math.hypot(x - center[0], y - center[1]) }).to all(be_within(0.01).of(100))
    expect(slices[0][45]).to eq([257.5, 118])
    expect(points(pie.marks, "pie-gap").map { |list| round(list) }).to eq([[center, [157.5, 17]], [center, [56.5, 118]]])
    expect(pie.elements.drop(1).map { |part| part.values_at(:type, :x, :y) }).to eq([[:rect, 275.5, 103], [:text, 295.5, 113], [:rect, 275.5, 121], [:text, 295.5, 131]])
    expect(pie.elements[1].values_at(:width, :height)).to eq([12, 12])

    ring = points(scene.call(hole: 0.25).marks, "pie-slice").first
    expect(ring.length).to eq(2 * 136)
    expect(round(ring.values_at(135, 136, -1))).to eq([[57.5, 118], [132.5, 118], [157.5, 93]])
    # The title moves the middle down and makes the pie smaller.
    titled = scene.call(title: "Title")
    expect(round(points(titled.marks, "pie-slice").first.values_at(0, -1))).to eq([[157.5, 40], [157.5, 129]])
    expect(titled.elements[1].values_at(:x, :y, :size)).to eq([200, 22, 15])
    expect(points(Inkplot.pie({ "a" => 1, "b" => 0 }).scene(width: 400, height: 236).marks, "pie-gap")).to eq([])
  end
end
