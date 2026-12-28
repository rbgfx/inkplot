# frozen_string_literal: true

# Draws scenes a second time in the slowest way: each quarter of a pixel asks every shape whether it covers its center.
# The rules for lines are those of SVG, so that a PNG file looks like the SVG file of the same chart.
RSpec.describe "The pixels of a PNG file" do
  before do
    require "tessel"
    require "glyphic"
  rescue LoadError
    skip "tessel and glyphic are not on the load path"
  end

  def scene(marks: [], elements: [], width: 40, height: 30, clip: [4.3, 3.2, 35.6, 26.9])
    Inkplot::Scene.new(width:, height:, background: "#FFFFFF", clip:, marks:, elements: [{ type: :rect, x: 0, y: 0, width:, height:, fill: "#FFFFFF" }, *elements])
  end

  def pixels(scene, scale: 1) = Inkplot::Renderers::PNG.render(scene, scale:).bytes.bytes.each_slice(4).to_a

  # Paints the areas over white. Each area is a test of a point, a color, and a clip.
  def paint(areas, scale: 1, width: 40, height: 30)
    parts = 2.0 * scale
    fine = Array.new((height * parts).to_i) do |row|
      Array.new((width * parts).to_i) do |column|
        x = (column + 0.5) / parts
        y = (row + 0.5) / parts
        areas.reduce([255, 255, 255]) do |under, (inside, (*color, alpha), clip)|
          left, top, right, bottom = clip&.map { |edge| (edge * parts).round / parts }
          next under if clip && !(x.between?(left, right) && y.between?(top, bottom))
          next under unless inside.call(x, y)

          under.zip(color).map { |low, high| low + ((high - low) * alpha / 255.0) }
        end
      end
    end
    Array.new(height * scale) { |row| Array.new(width * scale) { |column| [0, 1].product([0, 1]).map { |down, across| fine[(row * 2) + down][(column * 2) + across] }.transpose.map { |values| values.sum / 4.0 } } }.flatten(1)
  end

  def expect_same(scene, areas, scale: 1, message: nil)
    drawn = pixels(scene, scale:)
    wanted = paint(areas, scale:, width: scene.width, height: scene.height)
    wrong = drawn.zip(wanted).each_with_index.reject { |((*color, alpha), other), _| alpha == 255 && color.zip(other).all? { |a, b| (a - b).abs < 1.6 } }
    expect(wrong.map { |(color, other), index| [index % (scene.width * scale), index / (scene.width * scale), color, other.map(&:round)] }.first(5)).to eq([]), message && "#{message}: #{wrong.length} pixels, first #{wrong.first.inspect}"
  end

  def segment((x0, y0), (x1, y1), width)
    length = Math.hypot(x1 - x0, y1 - y0)
    lambda do |x, y|
      along = (((x - x0) * (x1 - x0)) + ((y - y0) * (y1 - y0))) / length
      across = (((x - x0) * (y1 - y0)) - ((y - y0) * (x1 - x0))) / length
      along.between?(0, length) && across.abs <= width / 2.0
    end
  end

  def disk((center_x, center_y), radius) = ->(x, y) { Math.hypot(x - center_x, y - center_y) <= radius }

  def polygon(points)
    lambda do |x, y|
      # The turns of a point that walks around the polygon, seen from here.
      turns = points.each_with_index.sum do |(x1, y1), index|
        x0, y0 = points[index - 1]
        a = [x0 - x, y0 - y]
        b = [x1 - x, y1 - y]
        Math.atan2((a[0] * b[1]) - (a[1] * b[0]), (a[0] * b[0]) + (a[1] * b[1]))
      end
      turns.abs > 1
    end
  end

  # The part between two pieces of a line on the outside of the turn.
  def corner(before, point, after, width, join)
    return disk(point, width / 2.0) if join == :round

    first, second = [[before, point], [point, after]].map { |(x0, y0), (x1, y1)| Math.hypot(x1 - x0, y1 - y0).then { |length| [(x1 - x0) / length, (y1 - y0) / length] } }
    side = (first[0] * second[1]) - (first[1] * second[0]) > 0 ? 1 : -1
    ends = [first, second].map { |x, y| [point[0] + (y * side * width / 2.0), point[1] - (x * side * width / 2.0)] }
    middle = [first[0] - second[0], first[1] - second[1]]
    # SVG cuts corners whose length is more than four times the width.
    half = Math.sqrt((1 + ((first[0] * second[0]) + (first[1] * second[1]))) / 2)
    tip = width / 2.0 / half / Math.hypot(*middle)
    points = join == :miter && 1 / half <= 4 ? [ends[0], [point[0] + (middle[0] * tip), point[1] + (middle[1] * tip)], ends[1]] : ends
    polygon([point, *points])
  end

  def any(shapes) = ->(x, y) { shapes.any? { |shape| shape.call(x, y) } }

  it "are those that lines with all corners, ends, and widths cover" do
    random = Random.new(3)
    %i[miter round bevel].product(%i[butt round], [1, 2]).each do |join, cap, scale|
      width = random.rand(1.0..6.0)
      points = Array.new(4) { |index| [6 + (index * 9) + random.rand(-3.0..3.0), index.even? ? random.rand(4.0..9.0) : random.rand(20.0..26.0)] }
      line = { type: :line, points:, stroke: "#0044AA", width:, cap:, join: }
      shapes = points.each_cons(2).map { |first, last| segment(first, last, width) } + points.each_cons(3).map { |before, point, after| corner(before, point, after, width, join) }
      shapes += [points.first, points.last].map { |point| disk(point, width / 2) } if cap == :round
      clip = [4.3, 3.2, 35.6, 26.9]
      expect_same(scene(marks: [line]), [[any(shapes), [0, 0x44, 0xAA, 255], clip]], scale:, message: [join, cap, scale, width, points].inspect)
    end
  end

  it "are those of a sharp corner, which is cut off when it is longer than four times the width" do
    { [[10, 25.9], [16, 8], [19, 25.9]] => :bevel, [[9, 26], [16, 8], [21, 26]] => :miter }.each do |points, drawn|
      shapes = points.each_cons(2).map { |first, last| segment(first, last, 2) } << corner(*points, 2, drawn)
      expect_same(scene(marks: [{ type: :line, points:, stroke: "#04a", width: 2 }]), [[any(shapes), [0, 0x44, 0xAA, 255], [4.3, 3.2, 35.6, 26.9]]], message: points.inspect)
    end
  end

  it "keep every point of a dashed line, and what a dense line touches in each column" do
    points = [[20, 25], [20.1, 5], [20.2, 25], [20.3, 5], [20.4, 25], [20.45, 15]]
    lengths = points.each_cons(2).map { |(x0, y0), (x1, y1)| Math.hypot(x1 - x0, y1 - y0) }
    shapes = points.each_cons(2).with_index.map do |(first, last), index|
      whole = segment(first, last, 1)
      before = lengths.first(index).sum
      ->(x, y) { whole.call(x, y) && (before + Math.hypot(x - first[0], y - first[1])) % 9 < 5 }
    end
    expect_same(scene(marks: [{ type: :line, points:, stroke: "#905", width: 1, dash: true }]), [[any(shapes), [0x99, 0, 0x55, 255], [4.3, 3.2, 35.6, 26.9]]])
    run = [[0.1, 5], [0.2, 9], [0.3, 1], [0.4, 4], [0.6, 3]]
    expect(Inkplot::Renderers::Raster.thin([*run, [1.2, 0], [1.3, 7]])).to eq([*run.values_at(0, 1, 2, 4), [1.2, 0], [1.3, 7]])
  end

  it "are the average of four, in which colors count as much as their alpha" do
    average = ->(*colors) { Inkplot::Renderers::PNG.send(:downsample, Tessel::Image.from_rgba(2, 2, colors.flatten.pack("C*"))).bytes.bytes }
    [
      [[200, 100, 50, 255], [10, 20, 30, 128], [90, 255, 0, 1], [0, 0, 255, 254]], [[9, 8, 7, 1]] * 4, [[250, 130, 3, 255], [1, 2, 3, 255], [4, 5, 6, 255], [7, 8, 9, 255]],
      [[250, 130, 3, 254], [1, 2, 3, 255], [4, 5, 6, 255], [7, 8, 9, 255]]
    ].each do |colors|
      alpha = colors.sum(&:last)
      expect(average.call(*colors)).to eq([0, 1, 2].map { |channel| colors.sum { |color| color[channel] * color[3] }.fdiv(alpha).round } << alpha.fdiv(4).round)
    end
    expect([average.call(*[[9, 8, 7, 0]] * 4), average.call([1, 2, 3, 0], *[[9, 8, 7, 0]] * 3)]).to eq([[0] * 4] * 2)
  end

  it "have usual values for what an element leaves out" do
    line = { type: :line, points: [[6, 6], [30, 20]], stroke: "#04a" }
    text = { type: :text, x: 8, y: 20, text: "LF", fill: "#04a" }
    [[line, { width: 1, cap: :butt, join: :miter }], [text, { size: 12, anchor: :start }]].each do |element, defaults|
      expect(pixels(scene(marks: [element]))).to eq(pixels(scene(marks: [element.merge(defaults)])))
    end
    [{ **line, points: [[6, 6]] }, { type: :polygon, points: [[6, 6], [30, 20]], fill: "#04a" }, { **text, text: nil }].each { |element| expect(pixels(scene(marks: [element])).uniq).to eq([[255] * 4]) }
    svg = Inkplot::Renderers::SVG.render(scene(marks: [line, { **line, points: [[6, 6]] }, { type: :polygon, points: [[1, 1], [2, 2], [3, 1]], fill: "red" }, { type: :circle, cx: 1, cy: nil, r: 3, fill: "red" }]))
    expect(svg.scan(/stroke-width="[^"]*"|fill-opacity="[^"]*"|cy="[^"]*"/)).to eq(['stroke-width="1"', 'fill-opacity="1"', 'cy="0"', 'stroke-width="0"'])
  end

  it "have the color of three, four, six, or eight digits" do
    { "#04a" => [0, 0x44, 0xAA], "#04af" => [0, 0x44, 0xAA], "#0044aa" => [0, 0x44, 0xAA], "#0044aa00" => [255] * 3, "Navy" => [0, 0, 128] }.each do |fill, color|
      expect(pixels(scene(marks: [{ type: :rect, x: 0, y: 0, width: 40, height: 30, fill: }]))[(15 * 40) + 20]).to eq([*color, 255]), fill
    end
    ["#12345", "#12345g", "nocolor", "#1234567"].each { |fill| expect { pixels(scene(marks: [{ type: :rect, x: 9, y: 9, width: 1, height: 1, fill: }])) }.to raise_error(ArgumentError, "unsupported PNG color: #{fill}") }
  end

  it "are those of points and their borders, whole at the edge" do
    clip = [10, 10, 30, 20]
    [[20, 15, 4], [20.3, 14.8, 3.7], [11, 19, 5.25], [38, 28.6, 4], [1, 2, 6]].each do |x, y, radius|
      plain = { type: :circle, cx: x, cy: y, r: radius, fill: "#cc7700" }
      expect_same(scene(marks: [plain], clip:), [[disk([x, y], radius), [0xcc, 0x77, 0, 255]]], message: [x, y, radius].inspect)
      expect_same(scene(marks: [{ **plain, r: 1, stroke: "#003", stroke_width: 3 }], clip:), [[disk([x, y], 2.5), [0, 0, 0x33, 255]]])
      expect_same(scene(marks: [{ **plain, opacity: 0.4 }], clip:), [[disk([x, y], radius), [0xcc, 0x77, 0, 102]]], scale: 2, message: "#{[x, y, radius]} clear")
      expect_same(scene(marks: [{ **plain, stroke: "#003", stroke_width: 1.5 }], clip:), [[disk([x, y], radius + 0.75), [0, 0, 0x33, 255]], [disk([x, y], radius - 0.75), [0xcc, 0x77, 0, 255]]], message: "#{[x, y, radius]} border")
    end
  end

  it "are those of areas and bars inside the plot" do
    clip = [4.3, 3.2, 35.6, 26.9]
    star = Array.new(5) { |index| [20.2 + (17.3 * Math.sin(index * 0.8 * Math::PI)), 15.1 - (14.6 * Math.cos(index * 0.8 * Math::PI))] }
    ring = [[2.1, 1.3], [38.2, 2.2], [37.1, 28.4], [3.3, 27.2], [2.1, 1.3], [9.2, 9.4], [9.7, 20.1], [28.3, 21.6], [27.1, 8.2], [9.2, 9.4]]
    [star, ring].each do |points|
      expect_same(scene(marks: [{ type: :polygon, points:, fill: "#228833", opacity: 0.5 }]), [[polygon(points), [0x22, 0x88, 0x33, 128], clip]])
      expect_same(scene(marks: [{ type: :polygon, points:, fill: "#22883380" }]), [[polygon(points), [0x22, 0x88, 0x33, 128], clip]], scale: 2)
    end
    [[1, 1, 9, 9], [8.2, 7.9, 10.3, 9.6], [30, 20, 9, 9], [30, 1, 0.1, 40], [36, 5, 2, 2], [5, 27, 2, 2]].each do |x, y, width, height|
      # Places and sizes are rounded to halves of a pixel.
      left, top, wide, high = [x, y, width, height].map { |value| (value * 2).round / 2.0 }
      inside = ->(px, py) { px.between?(left, left + wide) && py.between?(top, top + high) }
      expect_same(scene(marks: [{ type: :rect, x:, y:, width:, height:, fill: "#345" }]), [[inside, [0x33, 0x44, 0x55, 255], clip]])
    end
  end

  it "are those of the parts of a dashed line" do
    points = [[5.1, 25.3], [12.4, 6.2], [12.4, 6.2], [15.2, 6.9], [33.7, 24.8]]
    lengths = points.each_cons(2).map { |(x0, y0), (x1, y1)| Math.hypot(x1 - x0, y1 - y0) }
    # Five units of line and four units of gap follow each other around the corners.
    shapes = points.each_cons(2).zip(lengths).each_with_index.filter_map do |((first, last), length), index|
      next if length.zero?

      whole = segment(first, last, 2.5)
      before = lengths.first(index).sum
      ->(x, y) { whole.call(x, y) && (before + ((((x - first[0]) * (last[0] - first[0])) + ((y - first[1]) * (last[1] - first[1]))) / length)) % 9 < 5 }
    end
    [1, 3].each { |scale| expect_same(scene(marks: [{ type: :line, points:, stroke: "#905", width: 2.5, dash: true }]), [[any(shapes), [0x99, 0, 0x55, 255], [4.3, 3.2, 35.6, 26.9]]], scale:) }
  end

  it "are those of the dots of letters" do
    letters = [%w[10000 10000 10000 10000 10000 10000 11111], %w[11111 10000 10000 11110 10000 10000 10000]]
    dots = letters.each_with_index.flat_map { |rows, letter| rows.each_with_index.flat_map { |row, down| row.each_char.with_index.filter_map { |dot, across| [across + (letter * 6), down] if dot == "1" } } }
    clip = [6, 5, 30, 24]
    [[9, 15, 20, :start, nil], [18, 20, 22, :middle, nil], [9, 34, 11, :end, nil], [9, 8, 19, nil, 0], [18, 24, 15, :middle, -90], [9, 11, 21, :end, -90], [9, 11.5, 21.5, :start, 90], [18, 8, 15, :middle, -90], [18, 36, 15, :middle, -90]].each do |size, x, y, anchor, rotate|
      # The lines of the font are nine dots high, and seven of them are above the baseline. Letters are six dots wide.
      dot = size / 9
      start = { end: 12, middle: 6 }.fetch(anchor, 0)
      areas = dots.map do |across, down|
        sides = [[across - start, across - start + 1], [down - 7, down - 6]]
        sides = [sides[1], sides[0].map(&:-@).reverse] if rotate == -90
        sides = [sides[1].map(&:-@).reverse, sides[0]] if rotate == 90
        left, right, top, bottom = sides.flatten.zip([x, x, y, y]).map { |side, center| center + (side * dot) }
        ->(px, py) { px.between?(left, right) && py.between?(top, bottom) }
      end
      text = { type: :text, x:, y:, text: "LF", size:, anchor:, rotate:, fill: "#246" }
      expect_same(scene(elements: [text]), [[any(areas), [0x22, 0x44, 0x66, 255]]], message: [size, anchor, rotate].inspect)
      expect_same(scene(marks: [text], clip:), [[any(areas), [0x22, 0x44, 0x66, 255], clip]], scale: 2, message: [size, anchor, rotate, clip].inspect)
    end
  end
end
