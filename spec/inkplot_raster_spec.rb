# frozen_string_literal: true

require "rexml/document"
require "tempfile"
require "lookalike"

RSpec.describe "Inkplot PNG output" do
  let(:chart) do
    Inkplot.plot do |plot|
      plot.line([0, 1, 2], [0, 2, 1], color: "#1F4E79", cap: :round, join: :round)
      plot.line([0, 1, 2], [1, 0, 2], color: "#D55E00", join: :bevel)
      plot.scatter([0, 1, 2], [0, 2, 1], size: [1, 2, 3])
      plot.annotate(1, 1, "peak")
    end
  end

  it "gives an installation hint when optional raster dependencies are absent" do
    expect { chart.to_png(scale: 0) }.to raise_error(ArgumentError, /positive integer/)
    expect { chart.to_png }.to raise_error(LoadError, /install them with `gem install tessel glyphic`/) unless raster_dependencies?
  end

  it "draws the right axis with its ticks" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    chart = Inkplot.plot do |plot|
      plot.line([1, 2], [1, 2])
      plot.line([1, 2], [100, 300], axis: :y2)
    end
    image = chart.to_image
    column = 639.downto(400).find { |x| image[x, 60] != [255, 255, 255, 255] }
    beside = (18..326).reject { |y| image[column + 3, y] == [255, 255, 255, 255] }

    expect(column).to be_between(600, 610)
    expect(beside.slice_when { |a, b| b > a + 1 }.count).to eq(5)
  end

  it "renders anti-aliased PNG bytes, honors scale, and saves PNG files" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    image = chart.to_image(scale: 2)
    decoded = Tessel.decode(chart.to_png)
    expect([image.width, image.height]).to eq([1280, 720])
    expect([decoded.width, decoded.height]).to eq([640, 360])
    expect(image.bytes.bytes.each_slice(4).any? { |red, green, blue, alpha| alpha == 255 && red.between?(1, 254) && green.between?(1, 254) && blue.between?(1, 254) }).to be(true)

    file = Tempfile.new(["inkplot", ".png"])
    chart.save(file.path, scale: 2)
    expect(Tessel.read(file.path).width).to eq(1280)
  ensure
    file&.unlink
  end

  it "draws the charts of a grid as they look alone" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    other = Inkplot.bar({ "a" => 1, "b" => 2 }, width: 300, height: 200)
    image = Inkplot.grid([chart, other, other], title: "Report").to_image(scale: 2)

    expect([image.width, image.height]).to eq([1880, 2 * (36 + 360 + 200)])
    expect(image.crop(0, 72, 1280, 720).bytes).to eq(chart.to_image(scale: 2).bytes)
    expect(image.crop(1280, 72, 600, 720).bytes).to eq(other.to_image(height: 360, scale: 2).bytes)
    expect(image.crop(1280, 792, 600, 400).bytes.unpack("N*").uniq).to eq([0xffffffff])
  end

  it "preserves edge colors when downsampling transparent pixels" do
    skip "tessel is not on the load path" unless raster_dependencies?

    source = Tessel::Image.from_rgba(2, 2, ([255, 0, 0, 255] + ([0, 0, 0, 0] * 3)).pack("C*"))
    pixel = Inkplot::Renderers::PNG.send(:downsample, source).bytes.bytes

    expect(pixel).to eq([255, 0, 0, 64])
  end

  it "keeps a larger scatter point that shares a position with a smaller one" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    chart = Inkplot.scatter([1, 1, 2], [1, 1, 2], size: [1, 9, 1], color: "#FF0000")
    center = Inkplot.scatter([1, 2], [1, 2], size: [9, 1], color: "#FF0000")

    expect(chart.to_image.bytes).to eq(center.to_image.bytes)
  end

  it "draws a point in the corner of the plot whole" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    image = Inkplot.scatter([0, 10], [0, 10], color: "#FF0000").to_image
    pixels = image.bytes.unpack("N*").each_with_index.filter_map { |pixel, index| index.divmod(image.width) if pixel == 0xff0000ff }
    corner, opposite = pixels.partition { |y, _x| y < image.height / 2 }

    expect(corner.length).to eq(opposite.length)
    expect(corner.length).to be > 25
    expect(corner.map(&:last).minmax.reduce(:-)).to eq(corner.map(&:first).minmax.reduce(:-))
  end

  it "keeps single peaks of a line with many points in each pixel column" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    dense = Array.new(20_000, 0)
    dense[7777] = 10
    dense[12_345] = -5
    bounds = [Inkplot.line(dense, color: "#FF0000"), Inkplot.line([0, 7776, 7777, 7778, 12_344, 12_345, 12_346, 19_999], [0, 0, 10, 0, 0, -5, 0, 0], color: "#FF0000")].map do |chart|
      image = chart.to_image
      image.bytes.unpack("N*").each_with_index.filter_map { |pixel, index| index.divmod(image.width) if pixel == 0xff0000ff }.minmax
    end

    expect(bounds.first).to eq(bounds.last)
  end

  it "draws the caps of error bars on the edge of the plot whole" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    image = Inkplot.line([5, 5], error: 2, color: "#FF0000").to_image
    rows = image.bytes.unpack("N*").each_slice(image.width).map { |row| row.each_index.select { |x| row[x] == 0xff0000ff } }
    left, right = rows.max_by { |row| row.length < image.width / 2 ? row.length : 0 }.partition { |x| x < image.width / 2 }

    expect(left.length).to be_between(7, 9)
    expect(right.length).to eq(left.length)
  end

  it "renders every gallery chart at its own size" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    require_relative "../examples/gallery"
    InkplotGallery.charts.each do |pair|
      example = pair.last
      image = example.to_image
      expect([image.width, image.height]).to eq([example.width, example.height])
    end
  end

  it "matches stable PNG snapshots for all gallery charts" do
    require "glyphic"
    # Glyphic 0.2.0 and older draw lowercase letters as capitals.
    allow(Glyphic.default).to(receive(:glyph).and_wrap_original { |glyph, character| glyph.call(character.upcase) })
    require_relative "../examples/gallery"

    previous_font = Inkplot.config.font
    Inkplot.config.font = nil # Use Glyphic's embedded bitmap font; never depend on system fonts.
    InkplotGallery.charts.each do |name, chart|
      image = Tessel.decode(chart.to_png(width: 320, height: 180))
      Lookalike.assert_snapshot(image, "inkplot/#{name}", mode: :channel)
    end
  ensure
    Inkplot.config.font = previous_font
  end

  it "uses the configured TrueType font when one is available" do
    previous_font = Inkplot.config.font
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    font_path = ["/System/Library/Fonts/Supplemental/Arial.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"].find { |path| File.file?(path) }
    skip "no test TrueType font is installed" unless font_path

    Inkplot.config.font = font_path
    expect(Tessel.decode(chart.to_png).width).to eq(chart.width)
    unicode_chart = Inkplot.plot(title: "日 é") { |plot| plot.line([0, 1], [1, 2]) }
    expect { unicode_chart.to_png }.to output(/\AInkplot draws boxes for 日 in PNG files; /).to_stderr
  ensure
    Inkplot.config.font = previous_font
  end

  it "draws text with a font of twice the size, whose pixels it averages" do
    previous_font = Inkplot.config.font
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    path = ["/System/Library/Fonts/Supplemental/Arial.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"].find { |file| File.file?(file) }
    skip "no test TrueType font is installed" unless path

    Inkplot.config.font = path
    font = Glyphic.load(path, size: 26, antialias: true)
    expected = Tessel::Image.new(120, 60, fill: "#ffffff")
    layer = Tessel::Image.new(*font.measure("Ag"))
    font.draw(layer, 0, 0, "Ag", color: [0, 0x44, 0xAA, 255])
    expected.blit(layer, 10, 40 - font.ascent, blend: :alpha)
    scene = Inkplot::Scene.new(width: 60, height: 30, background: "#FFFFFF", clip: [0, 0, 60, 30], marks: [],
                               elements: [{ type: :rect, x: 0, y: 0, width: 60, height: 30, fill: "#FFFFFF" }, { type: :text, x: 5, y: 20, text: "Ag", size: 13, fill: "#04a" }])
    expect(Inkplot::Renderers::PNG.render(scene).bytes).to eq(Inkplot::Renderers::PNG.send(:downsample, expected).bytes)
  ensure
    Inkplot.config.font = previous_font
  end

  it "fills the parts of a line like any other polygon" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    require "tessel"
    random = Random.new(1)
    filler = Inkplot::Renderers::Raster::PathFiller
    200.times do |index|
      center, along, across = Array.new(3) { Array.new(2) { index.even? ? random.rand(-20.0..40.0) : random.rand(-40..80) / 2.0 } }
      corners = [[1, 1], [1, -1], [-1, -1], [-1, 1]].map { |a, b| center.zip(along, across).map { |middle, x, y| middle + (x * a) + (y * b) } }
      corners = corners.first(3) if (index % 3).zero?
      clip = [3, 2, 25, 17] if (index % 4) < 2
      fast, slow = Array.new(2) { Tessel::Image.new(30, 20, fill: "#ffffff") }
      filler.convex(fast, corners, [200, 40, 90, 120].pack("C4"), clip:)
      filler.fill(slow, corners, [200, 40, 90, 120], clip:)
      expect(fast.bytes == slow.bytes).to be(true), "#{corners.inspect} clip=#{clip.inspect}"
    end
  end

  it "draws lines and points in a color whose bytes start like a hexadecimal color" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    image = Inkplot.plot do |plot|
      plot.line([1, 2, 3], [1, 1, 1], color: "#234567")
      plot.scatter([1, 2, 3], [2, 2, 2], color: "#234567")
    end.to_image
    expect(image.bytes.unpack("N*").count(0x234567FF)).to be > 500
  end

  it "measures text with the chosen font" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    previous_font = Inkplot.config.font
    Dir.mktmpdir do |directory|
      path = File.join(directory, "wide.bdf")
      File.write(path, "STARTFONT 2.1\nFONT_ASCENT 1\nFONT_DESCENT 0\nSTARTCHAR A\nENCODING 65\nDWIDTH 20 0\nBBX 1 1 0 0\nBITMAP\n80\nENDCHAR\nENDFONT\n")
      Inkplot.config.font = path
      wide = Inkplot.plot { |plot| plot.y_axis(format: ->(_) { "A" * 5 }).then { plot.line([1, 2]) } }
      expect(wide.scene(width: 640, height: 360).clip.first).to eq((5 * 20) + 14)
    end
  ensure
    Inkplot.config.font = previous_font
  end

  it "names the chosen installed fonts in SVG files, but not font files" do
    previous_font = Inkplot.config.font
    allow(Inkplot::TextMetrics).to receive(:font_for).and_return(Struct.new(:line_height) { def measure(text) = [text.length * 6, 12] }.new(12))
    families = lambda do |font|
      Inkplot.config.font = font
      REXML::Document.new(chart.to_svg).get_elements("//text").map { |text| text.attributes["font-family"] }.uniq
    end
    default = families.call(nil).fetch(0)
    expect(families.call("fonts/Menlo.ttc")).to eq([default])
    expect(families.call(["Hiragino Sans", "R&D <Font>"])).to eq(["'Hiragino Sans', 'R&D <Font>', #{default}"])
  ensure
    Inkplot.config.font = previous_font
  end

  it "warns about characters that the built-in font does not have" do
    skip "tessel and glyphic are not on the load path" unless raster_dependencies?

    previous_font = Inkplot.config.font
    Inkplot.config.font = nil
    unicode_chart = Inkplot.plot(title: "日本語 a日") { |plot| plot.line([0, 1], [1, 2]) }
    expect { unicode_chart.to_png }.to output(/\AInkplot draws \? for 日 本 語 in PNG files; set Inkplot\.config\.font to a font with these characters\.( Find one with: glyphic fonts --for '日本語')?\n\z/).to_stderr
    many = Inkplot.plot(title: "一二三四五六七八九十百千") { |plot| plot.line([0, 1], [1, 2]) }
    expect { many.to_png }.to output(/ for 一 二 三 四 五 六 七 八 九 十 in PNG files; [^百]*\z/).to_stderr
    expect { many.to_png }.to output(/ Find one with: glyphic fonts --for '一二三四五六七八九十'\n\z/).to_stderr if Glyphic.respond_to?(:system_fonts)
    expect { Inkplot.plot { |plot| plot.line([0, 1], [1, 2]).annotate(0, 1, "日") }.to_png }.to output(/ for 日 in PNG files/).to_stderr
    expect { Inkplot.plot(title: "é") { |plot| plot.line([0, 1], [1, 2]) }.to_png }.not_to output.to_stderr
  ensure
    Inkplot.config.font = previous_font
  end

  def raster_dependencies?
    require "tessel"
    require "glyphic"
    true
  rescue LoadError
    false
  end
end
