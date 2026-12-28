# frozen_string_literal: true

require "csv"
require "open3"
require "rbconfig"
require "rexml/document"
require "tempfile"

RSpec.describe Inkplot do
  it "maps values to the eight-level sparkline and handles flat or empty data" do
    expect(described_class.sparkline([3, 1, 4, 1, 5, 9])).to eq("▃▁▄▁▅█")
    expect(described_class.sparkline([7, 7, 7])).to eq("▄▄▄")
    expect(described_class.sparkline([nil, Float::NAN])).to eq("")
  end

  describe "the command" do
    around { |example| Dir.mktmpdir { |directory| Dir.chdir(directory) { example.run } } }

    def inkplot(*arguments, input: "", environment: {})
      root = File.expand_path("..", __dir__)
      output, status = Open3.capture2e(environment, RbConfig.ruby, "-I#{root}/lib", "#{root}/exe/inkplot", *arguments, stdin_data: input)
      [output.dup.force_encoding("UTF-8"), status.exitstatus]
    end

    def texts(path) = File.read(path, encoding: "UTF-8").scan(%r{<text[^>]*>([^<]*)</text>}).flatten

    it "prints its version and help" do
      expect(inkplot("-v")).to eq(["#{Inkplot::VERSION}\n", 0])
      expect(inkplot("help")).to eq(inkplot("--help"))
    end

    it "draws all columns with numbers of a CSV file, or the chosen ones" do
      File.write("cities.csv", "\uFEFFmonth,Tokyo,note,Osaka\n2026-01,14,cold,9\n2026-02,16,,8\n")

      expect(inkplot("line", "cities.csv", "-t", "Warmth", "-o", "all.svg")).to eq(["all.svg\n", 0])
      expect(texts("all.svg")).to include("Warmth", "month", "Tokyo", "Osaka", "2026-01-05")
      expect(inkplot("bar", "cities.csv", "-y", "Osaka")).to eq(["chart.svg\n", 0])
      expect(texts("chart.svg")).to include("Osaka", "2026-01")
      expect(texts("chart.svg")).not_to include("Tokyo")
    end

    it "writes a PNG to the standard output" do
      root = File.expand_path("..", __dir__)
      output, status = Open3.capture2(RbConfig.ruby, "-I#{root}/lib", "#{root}/exe/inkplot", "line", "--size", "200x150", "-o", "-", stdin_data: "a,b\n1,2\n2,3\n", binmode: true)
      image = Tessel::PNG.decode(output)
      expect([image.width, image.height, status.exitstatus, Dir.children(".")]).to eq([200, 150, 0, []])
    end

    it "draws shares of a sum" do
      File.write("sales.csv", "quarter,shop,web\nQ1,30000,10000\nQ2,20000,20000\n")

      expect(inkplot("bar", "sales.csv", "--percent", "--show-values")).to eq(["chart.svg\n", 0])
      expect(texts("chart.svg")).to include("0%", "100%", "shop", "web")
      expect(File.read("chart.svg")).to include("Q1: 30000 (75%)", "Q1: 10000 (25%)")
      expect(inkplot("area", "--percent", "--max", "40", input: "x,a,b\n1,2,3\n2,3,4\n").last).to eq(0)
      expect(texts("chart.svg")).to include("40%")
      expect(texts("chart.svg")).not_to include("60%")
      expect(inkplot("line", "sales.csv", "--percent")).to eq(["inkplot: line charts do not use --percent\n", 1])
      expect(inkplot("bar", "sales.csv", "--percent", "--log")).to eq(["inkplot: --percent and --log do not work together\n", 1])
    end

    it "draws a chart for each value of a column, with the same axes and colors" do
      File.write("sales.csv", "city,month,kind,sales\nTokyo,1,tea,10\nTokyo,2,tea,20\nTokyo,1,juice,5\nOsaka,1,juice,300\nOsaka,3,juice,200\n")
      expect(inkplot("line", "sales.csv", "-x", "month", "-y", "sales", "-c", "kind", "--facet", "city", "-t", "All").last).to eq(0)
      expect(texts("chart.svg").tally).to include("Tokyo" => 1, "Osaka" => 1, "All" => 1, "300" => 2, "3" => 2)
      strokes = REXML::XPath.match(REXML::Document.new(File.read("chart.svg")), "//*[@class='mark-line']").map { |line| line.attributes["stroke"] }
      # Osaka has only the second kind.
      expect(strokes.last).to eq("#E69F00")

      expect(inkplot("histogram", "sales.csv", "-y", "sales", "-f", "city", "--bins", "3").last).to eq(0)
      expect(File.read("chart.svg").scan(/([\d.]+) to ([\d.]+): \d/).map { |low, high| (high.to_f - low.to_f).round }.uniq.length).to eq(1)
      expect(inkplot("pie", "sales.csv", "-x", "kind", "-y", "sales", "-f", "city", "--combine", "sum").last).to eq(0)
      expect(texts("chart.svg")).to include("tea (86%)", "tea (0%)", "juice (100%)")
      expect(inkplot("heatmap", "sales.csv", "-x", "month", "-y", "kind", "--value", "sales", "-f", "city").last).to eq(0)
      expect(texts("chart.svg").tally).to include("300" => be >= 2)
      { "town" => "there is no column town; the columns are city, month, kind, sales", "sales" => "--facet needs a column that no other option uses" }.each do |name, message|
        expect(inkplot("line", "sales.csv", "-y", "sales", "-f", name)).to eq(["inkplot: #{message}\n", 1])
      end
      many = (1..40).map { |index| "c#{index},1\n" }.join
      expect(inkplot("line", "-f", "a", input: "a,b\n#{many}")).to eq(["inkplot: a has 40 values, and --facet draws at most 36 charts\n", 1])
    end

    it "groups records by a column" do
      expect(inkplot("scatter", "-c", "kind", input: "x\ty\tkind\n1\t2\tred\n2\t3\tblue\n").last).to eq(0)
      expect(texts("chart.svg")).to include("red", "blue", "x", "y")
    end

    it "draws logarithmic axes and axes with given ends" do
      File.write("times.csv", "n,array,hash\n1,0.01,0.1\n100,3,0.1\n10000,20000,0.2\n")

      expect(inkplot("line", "times.csv", "--log", "--log-x")).to eq(["chart.svg\n", 0])
      expect(texts("chart.svg")).to include("0.01", "0.1", "1", "10", "1,000", "10,000")
      expect(inkplot("bar", "times.csv", "-y", "array", "--horizontal", "--log").last).to eq(0)
      expect(texts("chart.svg")).to include("0.01", "1,000")
      expect(inkplot("line", "times.csv", "-y", "hash", "--min", "0", "--max", "0.8").last).to eq(0)
      expect(texts("chart.svg")).to include("0", "0.8")
      expect(inkplot("line", "times.csv", "-y", "hash", "--reverse", "-o", "reverse.svg").last).to eq(0)
      expect(File.read("reverse.svg")).not_to eq(File.read("chart.svg"))
      expect(inkplot("bar", "times.csv", "--log", "--stacked")).to eq(["inkplot: --stacked and --log do not work together\n", 1])
      expect(inkplot("line", "--log-x", input: "day,x\n2026-01-01,3\n")).to eq(["inkplot: --log-x needs a column with numbers; day has none\n", 1])
      expect(inkplot("bar", "times.csv", "--log-x")).to eq(["inkplot: bar charts do not use --log-x\n", 1])
    end

    it "reads JSON records, values, and columns" do
      ['{"Ruby": 3, "C": 1}', '[{"name": "Ruby", "size": 3}, {"name": "C", "size": 1}]', '{"name": ["Ruby", "C"], "size": [3, 1]}'].each do |json|
        expect(inkplot("pie", input: json).last).to eq(0)
        expect(texts("chart.svg")).to eq(["Ruby (75%)", "C (25%)"])
      end
    end

    it "reads a JSON value from each line" do
      expect(inkplot("pie", input: %({"name": "Ruby", "size": 3}\n\n{"name": "C", "size": 1}\n)).last).to eq(0)
      expect(texts("chart.svg")).to eq(["Ruby (75%)", "C (25%)"])

      message, status = inkplot("pie", input: %({"name": "Ruby", "size": 3}\n{"name": "C",\n))
      expect([message, status]).to match([/\Ainkplot: line 2 is not valid JSON: /, 1])
      expect(inkplot("pie", input: %({"name": "Ruby",\n"size":\n)).first).not_to include("is not valid JSON:")
    end

    it "reads the tables of Markdown and databases" do
      ["| name | size |\n|:-----|-----:|\n| a \\| b | 3 |\n| C | 1 |\n", " name  | size \n-------+------\n a / b |    3\n C     |    1\n(2 rows)\n\n",
       "+-------+------+\n| name  | size |\n+-------+------+\n| a / b |    3 |\n| C     |    1 |\n+-------+------+\n", "name|size\na / b|3\nC|1\n"].each do |table|
        expect(inkplot("pie", input: table).last).to eq(0)
        expect(texts("chart.svg")).to match([match(%r{\Aa [|/] b \(75%\)\z}), "C (25%)"])
      end
    end

    it "draws histograms, box plots, and heatmaps of a table" do
      table = "id,a,b\nr1,1,4\nr2,2,5\nr3,3,7\n"
      expect(%w[histogram box heatmap].map { |type| inkplot(type, "-o", "#{type}.svg", input: table).last }).to eq([0, 0, 0])
      expect(texts("box.svg")).to include("a", "b")
      expect(texts("heatmap.svg")).to include("r1", "r3", "a", "b", "7")
    end

    it "reads Japanese files of Excel without a locale" do
      File.binwrite("売上.csv", "年,売上\n2025,120\n2026,150\n".encode("Windows-31J"))

      expect(inkplot("bar", "売上.csv", "-t", "推移", environment: { "LC_ALL" => "C" })).to eq(["chart.svg\n", 0])
      expect(texts("chart.svg")).to include("年", "売上", "推移", "2025")
    end

    it "reads numbers as people write them" do
      { "city,people,share\nTokyo,\"14,047,594\",11.1%\nOsaka,\"8,837,685\",7%\n" => ["Tokyo: 14047594", "Osaka: 8837685"],
        "city;people\nParis;2,5\nLyon; 0,5\n" => ["Paris: 2.5", "Lyon: 0.5"],
        "city,people\nParis,\"$1,200\"\nLyon,-3 €\nOsaka,¥12\n" => ["Paris: 1200", "Lyon: -3", "Osaka: 12"] }.each do |table, values|
        expect(inkplot("bar", "-y", "people", input: table).last).to eq(0)
        expect(File.read("chart.svg")).to include(*values)
      end
    end

    it "reads amounts in the strings of JSON" do
      expect(inkplot("bar", input: '[{"name": "007", "v": "$1,200"}, {"name": "b", "v": "12.5"}]').last).to eq(0)
      expect(File.read("chart.svg")).to include("007: 1200", "b: 12.5")
    end

    it "draws a single column in the order of its rows" do
      expect(inkplot("line", "--points", input: "3\n5\n4\n").last).to eq(0)
      expect(File.read("chart.svg")).to include("2: 5", "3: 4")
      expect(inkplot("bar", input: %({"size": 3}\n{"size": 3})).last).to eq(0)
      expect(texts("chart.svg")).to include("1", "2", "size")
      # The names of these rows can be counted.
      expect(inkplot("bar", "--combine", "count", input: "size\n3\n3\n4\n").last).to eq(0)
      expect(File.read("chart.svg")).to include("3: 2", "4: 1")
      expect(inkplot("bar", input: "name\na\nb\n")).to eq(["inkplot: no column has numbers\n", 1])
    end

    it "separates the thousands of large values" do
      expect(inkplot("bar", input: "a,b\nx,30000\ny,20000\n").last).to eq(0)
      expect(texts("chart.svg")).to include("30,000")
      expect(inkplot("bar", "--horizontal", input: "a,b\nx,30000\ny,20000\n").last).to eq(0)
      expect(texts("chart.svg")).to include("30,000")
    end

    it "passes the options of a type to its marks" do
      table = "a,b\n1,2\n2,3\n3,7\n"
      expect(inkplot("bar", "--show-values", input: table).last).to eq(0)
      expect(File.read("chart.svg")).to include(">7</text>")
      expect(inkplot("scatter", "--trend", input: table).last).to eq(0)
      expect(File.read("chart.svg")).to include("R²")
      expect(inkplot("line", "--points", input: table).last).to eq(0)
      expect(File.read("chart.svg").scan("<circle").length).to eq(3)
      expect(inkplot("line", "--trend", input: table)).to eq(["inkplot: line charts do not use --trend\n", 1])
      expect(inkplot("pie", "--show-values", input: table)).to eq(["inkplot: pie charts do not use --show-values\n", 1])
    end

    it "draws the histogram of the column that -x or -y names" do
      %w[-x -y].each do |option|
        expect(inkplot("histogram", option, "a", input: "a,b\n1,20\n2,30\n3,70\n").last).to eq(0)
        expect(texts("chart.svg")).to include("a")
        expect(texts("chart.svg")).not_to include("b", "20")
      end
    end

    it "combines the rows with the same name" do
      table = "city,kind,sales\nTokyo,a,5\nOsaka,a,3\nTokyo,b,2\nTokyo,a,4\nOsaka,b,\n"
      values = lambda do |*options|
        expect(inkplot(*options, input: table).last).to eq(0)
        File.read("chart.svg").scan(%r{<title>(.*?)</title>}m).flatten.map { |title| title.tr("\n", " ") }
      end
      expect(values.call("bar", "--combine", "sum")).to eq(["sales Tokyo: 11", "sales Osaka: 3"])
      expect(values.call("bar", "-c", "kind", "--combine", "mean")).to eq(["a Tokyo: 4.5", "a Osaka: 3", "b Tokyo: 2"])
      expect(values.call("bar", "--combine", "count")).to eq(["count Tokyo: 3", "count Osaka: 2"])
      expect(values.call("pie", "--combine", "sum")).to eq(["Tokyo: 11 (79%)", "Osaka: 3 (21%)"])
      expect(inkplot("bar", input: table)).to eq(["inkplot: Tokyo is in more than one row; add --combine sum, mean, or count\n", 1])
      expect(inkplot("bar", "-y", "sales", "-c", "sales", "--combine", "sum", input: table)).to eq(["inkplot: --combine cannot use column sales for both names and values\n", 1])
      expect(inkplot("bar", "-x", "sales", input: table)).to eq(["inkplot: no other column has numbers\n", 1])
      expect(inkplot("bar", "-x", "city", "--combine", "count", input: "city\nTokyo\nTokyo\n").last).to eq(0)
    end

    it "draws the shares of a sum that is zero" do
      expect(inkplot("area", "--percent", input: "city,a\nTokyo,0\n")).to eq(["chart.svg\n", 0])
      expect(File.read("chart.svg")).to include("<title>a\nTokyo: 0</title>")
    end

    it "draws a moving average" do
      points = lambda do |*options, input:|
        expect(inkplot("line", "--points", *options, input:)).to eq(["chart.svg\n", 0])
        File.read("chart.svg").scan(%r{<circle[^>]*><title>(.*?)</title>}m).flatten.map { |title| title.tr("\n", " ") }
      end
      expect(points.call("--average", "3", input: "day,a\n1,3\n2,6\n3,0\n4,\n5,9\n")).to eq(["a 3: 3", "a 4: 3", "a 5: 4.5"])
      expect(texts("chart.svg")).to include("a (average of 3)")
      expect(points.call("--average", "2", "-c", "k", input: "day,k,a\n1,p,1\n1,q,5\n2,p,3\n2,q,7\n")).to eq(["p 2: 2", "q 2: 6"])

      expect(inkplot("line", "--average", "9", input: "day,a\n1,3\n")).to eq(["inkplot: --average 9 needs at least 9 rows\n", 1])
      expect(inkplot("line", "--average", "0", input: "day,a\n1,3\n")).to eq(["inkplot: --average needs a positive number\n", 1])
      expect(inkplot("bar", "--average", "2", input: "day,a\n1,3\n")).to eq(["inkplot: bar charts do not use --average\n", 1])
    end

    it "puts the largest bars and slices first" do
      table = "city,kind,sales\nOsaka,a,3\nTokyo,a,5\nNaha,b,1\nOsaka,b,4\nKobe,b,2\n"
      cities = %w[Osaka Tokyo Naha Kobe]
      names = lambda do |*options|
        expect(inkplot(*options, input: table).last).to eq(0)
        texts("chart.svg") & cities
      end
      expect(names.call("bar", "-c", "kind")).to eq(%w[Osaka Tokyo Naha Kobe])
      expect(names.call("bar", "-c", "kind", "--sort")).to eq(%w[Osaka Tokyo Kobe Naha])
      expect(names.call("bar", "--combine", "sum", "--top", "2")).to eq(%w[Osaka Tokyo])

      heights = lambda do |*options|
        inkplot("bar", "-c", "kind", "--horizontal", *options, input: table)
        File.read("chart.svg").scan(%r{<text[^>]*?\by="([\d.]+)"[^>]*>(\w+)</text>}).to_h(&:reverse).values_at("Osaka", "Naha").map(&:to_f)
      end
      expect(heights.call.reduce(:>)).to be(true)
      expect(heights.call("--sort").reduce(:<)).to be(true)

      expect(inkplot("pie", "--combine", "sum", "--top", "1", input: table).last).to eq(0)
      expect(File.read("chart.svg").scan(%r{<title>(.*?)</title>}m).flatten).to eq(["Osaka: 7 (47%)", "other: 8 (53%)"])
      expect(inkplot("bar", "--top", "1", input: "city,sales\nNaha,\nKobe,-3\n").last).to eq(0)
      expect(texts("chart.svg")).to include("Kobe")
      expect(inkplot("bar", "--top", "0", input: table)).to eq(["inkplot: --top needs a positive number\n", 1])
      expect(inkplot("bar", "--sort", "-f", "kind", input: table)).to eq(["inkplot: --sort and --facet do not work together\n", 1])
    end

    it "names the axes of horizontal bars" do
      bottom = lambda do |*options|
        inkplot("bar", *options, input: "city,people\nTokyo,3\n")
        File.read("chart.svg")[%r{<text(?![^>]*rotate)[^>]*>(city|people)</text>}, 1]
      end
      expect([bottom.call, bottom.call("--horizontal")]).to eq(%w[city people])
    end

    it "keeps the first row of a table without names" do
      expect(inkplot("line", input: "1,20\n2,30\n").last).to eq(0)
      expect(texts("chart.svg")).to include("column 1", "column 2", "1", "20")
    end

    it "explains mistakes" do
      table = "month,Tokyo\n1,2\n"
      expect(inkplot("lines", input: table)).to eq(["inkplot: unknown type: lines; use line, step, area, scatter, bar, box, histogram, heatmap, pie\n", 1])
      expect(inkplot("line", "-y", "Kyoto", input: table)).to eq(["inkplot: there is no column Kyoto; the columns are month, Tokyo\n", 1])
      expect(inkplot("line", input: "a,b\nx,y\n")).to eq(["inkplot: no column has numbers\n", 1])
      expect(inkplot("line", input: "a,b\n")).to eq(["inkplot: the data have no rows\n", 1])
      expect(inkplot("line", input: "a,b\n\"x,1\n")).to match([/\Ainkplot: .*quoted/, 1])
      expect(inkplot("line", "missing.csv")).to eq(["inkplot: No such file or directory - missing.csv\n", 1])
    end
  end

  it "describes a chart without its data" do
    expect(Inkplot.line([1, 3, 2], width: 320, height: 200).inspect).to eq("#<Inkplot::Chart 320x200>")
  end

  it "exposes SVG notebook output and a lazy Inlay adapter" do
    chart = Inkplot.line([1, 3, 2])
    adapter = chart.to_inlay

    expect(chart._repr_svg_).to eq(chart.to_svg)
    expect(adapter[:svg]).to eq(chart.to_svg)
    expect(adapter[:png]).to respond_to(:call)
  end

  it "normalizes numeric vectors, hashes, CSV rows, and mixed record keys" do
    expect(Inkplot::Data.points([2, nil, Float::NAN, 4]).map { |point| point.values_at(:x, :y) }).to eq([[0, 2.0], [1, nil], [2, nil], [3, 4.0]])
    expect(Inkplot::Data.points({ "Ruby" => "42", "Go" => 20 }).map { |point| point.values_at(:x, :y) }).to eq([["Ruby", 42.0], ["Go", 20.0]])
    rows = [{ "date" => "2026-01", :amount => "12", "region" => "north" }, { :date => "2026-02", "amount" => 16, "region" => "south" }]
    expect(Inkplot::Data.points(rows, x: :date, y: "amount").map { |point| point.values_at(:x, :y) }).to eq([["2026-01", 12.0], ["2026-02", 16.0]])
    table = CSV.parse("x,y\na,2\nb,3", headers: true)
    expect(Inkplot::Data.rows(table, x: "x", y: "y").map { |point| point.values_at(:x, :y) }).to eq([["a", 2.0], ["b", 3.0]])
  end

  it "derives nice linear ticks across positive, negative, and narrow ranges" do
    expect(Inkplot::Ticks.linear(0, 1)).to eq([0.0, 0.5, 1.0])
    expect(Inkplot::Ticks.linear(-2, 2)).to eq([-2, -1, 0, 1, 2])
    expect(Inkplot::Ticks.linear(0, 1234)).to eq([0, 500, 1000])
    expect(Inkplot::Scales::Log.new([1, 100]).ticks).to include(1, 10, 100)
    expect(Inkplot::Ticks.linear(0.00012, 0.00078).map { |tick| (tick * 1_000_000).round }).to eq([200, 400, 600])
    tiny = Inkplot::Ticks.linear(0.0, 2e-9)
    expect(tiny.map { |tick| Inkplot::Ticks.number_label(tick) }.uniq.length).to eq(tiny.length)
    smallest = Float::MIN * Float::EPSILON
    expect(Inkplot::Ticks.linear(0.0, smallest)).to eq([0.0, smallest])
    expect { Inkplot::Scales::Linear.new([1, 2], min: 4, max: 2) }.to raise_error(ArgumentError, /less than maximum/)
  end

  it "selects second, hour, month, and year time tick labels" do
    second = Inkplot::Scales::Time.new([Time.utc(2026, 1, 1), Time.utc(2026, 1, 1, 0, 1)])
    hour = Inkplot::Scales::Time.new([Time.utc(2026, 1, 1), Time.utc(2026, 1, 1, 6)])
    month = Inkplot::Scales::Time.new([Time.utc(2026, 1, 1), Time.utc(2026, 9, 1)])
    year = Inkplot::Scales::Time.new([Time.utc(2020, 1, 1), Time.utc(2040, 1, 1)])

    expect(second.ticks.map { |tick| second.format(tick) }).to include("00:00:15")
    expect(hour.ticks.map { |tick| hour.format(tick) }).to include("03:00")
    expect(month.ticks.map { |tick| month.format(tick) }).to include("2026-05")
    expect(year.ticks.map { |tick| year.format(tick) }).to include("2030")
  end

  it "scales ordered categories" do
    band = Inkplot::Scales::Band.new(%w[b a c], order: %w[a b c])
    band.range = [0, 90]
    expect(band.ticks).to eq(%w[a b c])
    expect([band.map("a"), band.map("c")]).to eq([15, 75])
  end

  it "estimates ASCII and wide-character text without optional fonts" do
    expect(Inkplot::TextMetrics.width("aあ", 10)).to be_within(0.01).of(15.8)
  end

  it "scales Time and Date values, formats ticks, and rejects mixed UTC offsets" do
    values = [Time.new(2026, 1, 1, 0, 0, 0, "+09:00"), Time.new(2026, 1, 20, 0, 0, 0, "+09:00")]
    scale = Inkplot::Scales::Time.new(values)
    scale.range = [0, 100]

    expect(scale.map(values.first)).to eq(0)
    expect(scale.format(scale.ticks.first)).to match(/2026/)
    expect(Inkplot::Scales::Time.new([Date.new(2026, 1, 1), Date.new(2026, 2, 1)]).ticks).not_to be_empty
    expect(Inkplot.plot { |plot| plot.line(values, [1, 2]) }.to_svg).to include("2026")
    expect { Inkplot::Scales::Time.new([Time.utc(2026), Time.new(2026, 1, 2, 0, 0, 0, "+09:00")]) }.to raise_error(ArgumentError, /same time zone/)
  end

  it "keeps daylight-saving Time values in their shared local zone" do
    previous_timezone = ENV.fetch("TZ", nil)
    ENV["TZ"] = "America/New_York"
    values = [Time.local(2026, 3, 7, 12), Time.local(2026, 3, 9, 12)]

    expect(values.map(&:utc_offset).uniq.length).to eq(2)
    expect(Inkplot::Scales::Time.new(values).ticks).not_to be_empty
  ensure
    ENV["TZ"] = previous_timezone
  end

  it "names the day on hour axes that span several days" do
    nights = Inkplot::Scales::Time.new([Time.utc(2026, 11, 3, 20), Time.utc(2026, 11, 4, 6)])
    days = Inkplot::Scales::Time.new([Time.utc(2026, 11, 3), Time.utc(2026, 11, 5, 12)])

    expect(nights.ticks.map { |tick| nights.format(tick) }).to eq(["21:00", "2026-11-04", "03:00", "06:00"])
    expect(days.ticks.map { |tick| days.format(tick) }).to eq(["2026-11-03", "12:00", "2026-11-04", "12:00", "2026-11-05", "12:00"])
  end

  it "keeps month and year ticks inside the data" do
    months = Inkplot::Scales::Time.new([Date.new(2026, 1, 31), Date.new(2026, 12, 31)])
    years = Inkplot::Scales::Time.new([Date.new(2020, 6, 1), Date.new(2026, 6, 1)])

    expect(months.format(months.ticks.first)).to eq("2026-03")
    expect(years.format(years.ticks.first)).to eq("2021")
  end

  it "makes room for the last label of a time axis" do
    chart = Inkplot.line((Date.new(2026, 11, 1)..Date.new(2026, 11, 30)).to_a, (1..30).to_a)
    scene = Inkplot::SceneBuilder.call(chart, width: 640, height: 360)
    label = scene.elements.find { |element| element[:text] == "2026-11-30" }

    expect(label[:x] + (Inkplot::TextMetrics.width(label[:text], 10) / 2)).to be <= 640
  end

  it "reads dates and times from strings on a time axis" do
    dates = Inkplot::Scales::Time.new(["2026-11-01", "2026/11/8", nil, "2026-12"])
    dates.range = [0, 30]
    times = Inkplot::Scales::Time.new(["2026-11-01 10:00", "2026-11-01T16:00:00"], min: "2026-11-01 09:00")
    zoned = Inkplot::Scales::Time.new(["2026-11-01T10:00:00+09:00", "2026-11-01T16:00:00+09:00"])

    expect(["2026-11-01", "2026/11/8", Date.new(2026, 12, 1)].map { |value| dates.map(value) }).to eq([0, 7, 30])
    expect(times.domain).to eq([Time.local(2026, 11, 1, 9).to_f, Time.local(2026, 11, 1, 16).to_f])
    expect(zoned.format(zoned.ticks.first)).to eq("10:00")
    ["Monday", "2026-13-01", "2026-11-01 lunch", 5].each do |value|
      expect { Inkplot::Scales::Time.new([value]) }.to raise_error(ArgumentError, /time axis/)
    end
  end

  it "labels log axes whose data stay between two powers of ten" do
    expect(Inkplot::Scales::Log.new([30, 48]).ticks).to eq([30, 35, 40, 45])
    expect(Inkplot::Scales::Log.new([30, 80]).ticks).to eq([40, 60, 80])
  end

  it "gives whole numbers in a narrow range one bin each" do
    dice = [1, 1, 2, 3, 3, 3, 4, 5, 6, 6] * 10
    expect(Inkplot::Histogram.points(dice, :auto).map { |bin| bin.values_at(:x, :y) }).to eq([[1, 20], [2, 10], [3, 30], [4, 10], [5, 10], [6, 20]])
    expect(Inkplot::Histogram.points([4, 4], :auto).map { |bin| bin.values_at(:x0, :x1, :y) }).to eq([[3.5, 4.5, 2]])
    expect(Inkplot::Histogram.points([1e16, 1e16], :auto).sum { |bin| bin[:y] }).to eq(2)
  end

  it "bins histogram data using fixed edges and Freedman-Diaconis auto sizing" do
    chart = Inkplot.histogram([0, 1, 2, 3, 4], bins: [0, 2, 4])
    points = chart.builder.series.first.points

    expect(points.map { |point| point[:y] }).to eq([2, 3])
    expect(chart.to_svg).to include("histogram-mark")
    expect(Inkplot.histogram([1, 1, 1, 2, 3], bins: :auto).builder.series.first.points.sum { |point| point[:y] }).to eq(5)
    expect(Inkplot.histogram([0, 0, 0, 0, 1_000_000], bins: :auto).builder.series.first.points.length).to eq(4)
    expect { Inkplot.histogram([1, 2], bins: 0) }.to raise_error(ArgumentError, /bins must be/)
    expect { Inkplot.histogram([1, 2], bins: [0, 2, 1]) }.to raise_error(ArgumentError, /strictly increasing/)
  end

  it "keeps histogram bins finite and distinct at floating point extremes" do
    [[-1e308, 1e308], [9e307, 1e308], [1e308, 1e308], [5e-324, 1e-323]].each do |values|
      points = Inkplot::Histogram.points(values, 2)
      expect(points.sum { |point| point[:y] }).to eq(values.length)
      expect(points.all? { |point| point.values_at(:x, :x0, :x1).all?(&:finite?) && point[:x0] < point[:x1] }).to be(true)
      expect(Inkplot.histogram(values, bins: 2).to_svg).not_to match(/NaN|Infinity|Inf"/)
    end
  end

  it "creates escaped, valid SVG for line, scatter, step, area, rules, and legend" do
    chart = Inkplot.plot(title: "A <trend>", theme: :dark) do |plot|
      plot.x_axis(label: "Week <1>")
      plot.y_axis(label: "Amount", min: 0)
      plot.line([0, 1, 2, 3], [2, nil, 4, 3], label: "p50", gaps: :break)
      plot.line([0, 1, 2], [1, 2, 1], label: "p99", dash: true)
      plot.scatter([0, 1, 2], [1, 3, 2], label: "samples", size: [1, 2, 3])
      plot.step([0, 1, 2], [3, 2, 4])
      plot.area([0, 1, 2], [0.5, 1, 0.7])
      plot.hline(2.5, label: "SLO")
      plot.vline(1)
    end
    svg = chart.to_svg
    document = REXML::Document.new(svg)

    expect(document.root.attributes["viewBox"]).to eq("0 0 640 360")
    expect(svg).to include("A &lt;trend&gt;", "Week &lt;1&gt;", "series-marks", "stroke-dasharray", "mark-area")
    expect(svg).not_to include("NaN", "Infinity", "href=")
  end

  it "rejects dimensions that cannot fit the axes and legend" do
    narrow = Inkplot.plot(width: 120, height: 100) do |plot|
      plot.line([1, 2], label: "first")
      plot.line([2, 3], label: "second")
    end
    expect { narrow.to_svg }.to raise_error(ArgumentError, /too small for labels or legend/)
  end

  it "uses the dark palette, warns on palette cycling, and omits a single-series legend" do
    expect(Inkplot::Theme.colors(:dark)[:background]).to eq("#171B22")
    expect(Inkplot::Theme.series_color(8, :dark)).not_to eq(Inkplot::Theme::PALETTE.first)
    single = Inkplot.plot { |plot| plot.line([0, 1], [1, 2], label: "only") }.to_svg
    expect(single).not_to include(">only</text>")

    crowded = Inkplot.plot do |plot|
      9.times { |index| plot.line([0, 1], [index, index + 1], label: "series #{index}") }
    end
    expect { crowded.to_svg }.to output(/cycles its eight-color palette/).to_stderr
  end

  it "warns about bars that cover each other" do
    bars = ->(**options) { -> { Inkplot.plot { |plot| plot.bar(%w[Tokyo Osaka Tokyo], [5, 3, 2], **options) }.to_svg } }
    expect(&bars.call).to output("Inkplot draws several bars on top of each other at Tokyo; add up their values, or use stacked: true.\n").to_stderr
    expect(&bars.call(stacked: true)).not_to output.to_stderr
    expect { Inkplot.bar(%w[Tokyo Tokyo], [5, nil]).to_svg }.not_to output.to_stderr
  end

  it "renders annotation and rule labels and avoids crowded category labels" do
    categories = (1..6).map { |index| "long_category_label_number_#{index}" }
    chart = Inkplot.plot(width: 420, title: "Annotations") do |plot|
      plot.line(categories, [1, 3, 2, 4, 3, 5])
      plot.hline(3, label: "target")
      plot.vline(categories[2], label: "release")
      plot.annotate(categories[4], 4, "note")
    end
    svg = chart.to_svg
    document = REXML::Document.new(svg)
    labels = REXML::XPath.match(document, "//svg:text", { "svg" => "http://www.w3.org/2000/svg" }).map(&:text)

    expect(labels).to include("target", "release", "note")
    expect(svg).to include('transform="rotate(-45')
    expect(labels & categories).to eq(categories)

    crowded = Inkplot.bar((1..200).to_h { |index| ["item #{index}", index] })
    expect(tick_labels(crowded, "end", size: 10).length).to be_between(10, 45)
  end

  it "colors spans behind the marks, up to the edges of the plot" do
    spans = lambda do |x, y, ranges, y_axis = {}|
      chart = Inkplot.plot do |plot|
        plot.y_axis(**y_axis)
        plot.line(x, y)
        ranges.each { |method, range| plot.public_send(method, range, label: "span") }
      end
      scene = Inkplot::SceneBuilder.call(chart, width: 400, height: 300)
      left, top, right, bottom = scene.clip
      scene.marks.take_while { |mark| mark[:class] == "span" }.map do |mark|
        xs, ys = mark[:points].transpose.map(&:minmax)
        [*xs.map { |value| ((value - left) / (right - left).to_f).round(2) }, *ys.reverse.map { |value| ((bottom - value) / (bottom - top).to_f).round(2) }]
      end
    end

    limits = { min: 0, max: 10 }
    expect(spans.call([0, 10], [0, 10], [[:hspan, 4..6], [:vspan, ..5]], limits)).to eq([[0, 1, 0.4, 0.6], [0, 0.5, 0, 1]])
    expect(spans.call([0, 10], [0, 10], [[:vspan, 8..99], [:vspan, 20..30], [:vspan, "a".."b"]])).to eq([[0.8, 1, 0, 1]])
    expect(spans.call(%w[a b c d], [1, 2, 3, 4], [[:vspan, "b".."c"], [:vspan, "x".."c"]])).to eq([[0.25, 0.75, 0, 1]])
    expect(spans.call([Date.new(2026, 1, 1), Date.new(2026, 1, 11)], [1, 2], [[:vspan, "2026-01-06"..]])).to eq([[0.5, 1, 0, 1]])
    expect(spans.call([1, 2], [1, 100], [[:vspan, 0..1.5], [:hspan, ..10]], { scale: :log })).to eq([[0, 0.5, 0, 1], [0, 1, 0, 0.5]])
  end

  it "extends the y axis to a span, and rejects spans without numbers" do
    chart = ->(range) { Inkplot.plot { |plot| plot.line([1, 2]).then { plot.hspan(range) } } }
    expect(chart.call(80..90).to_svg).to include(">100</text>")
    expect { chart.call(5) }.to raise_error(ArgumentError, /range with at least one end/)
    expect { chart.call("a".."b") }.to raise_error(ArgumentError, /finite and numeric/)
  end

  it "places an annotation beside the dot at its position" do
    place = lambda do |x, y, anchor|
      chart = Inkplot.plot do |plot|
        plot.scatter([1, 2, 3], [1, 2, 3], radius: 6)
        plot.annotate(x, y, "note", anchor:)
      end
      document = REXML::Document.new(chart.to_svg)
      dot = REXML::XPath.match(document, "//*[@class='series-point']")[x.floor - 1]
      text = REXML::XPath.match(document, "//*[local-name()='text']").find { |node| node.text == "note" }
      [text.attributes["text-anchor"], *%w[x y].map { |name| (text.attributes[name].to_f - dot.attributes["c#{name}"].to_f).round(1) }]
    end

    expect(place.call(2, 2, :start)).to eq(["start", 10, 4])
    expect(place.call(2, 2, :end)).to eq(["end", -10, 4])
    expect(place.call(2, 2, :middle)).to eq(["middle", 0, -10])
    expect(place.call(2.5, 2, :start).last).to eq(0)
    # Beside the last dot, in the top right corner, there is only room on the left, and none above.
    expect(place.call(3, 3, :start)).to eq(["end", -10, 9])
    expect(place.call(1, 1, :end).first(2)).to eq(["start", 10])
  end

  it "shortens texts that do not fit into the chart" do
    long = "Documentation and translation of every published article and all of its supporting material"
    title = "#{long} for readers in all regions"
    { false => %w[end 10], true => %w[end 11] }.each do |horizontal, (anchor, size)|
      chart = Inkplot.bar({ long => 1, "Short" => 2 }, horizontal:, title:)
      labels = tick_labels(chart, anchor, size:)
      shortened = labels.find { |label| label.end_with?("...") }

      expect(labels).to include("Short")
      expect(long).to start_with(shortened.delete_suffix("..."))
      expect(shortened.length).to be > 20
      expect(tick_labels(chart, "middle", size: 15).first).to match(/\ADocumentation .+\.\.\.\z/)
    end
    wide = Inkplot.bar({ "Customer support response time" => 1 }, horizontal: true)
    expect(tick_labels(wide, "end")).to eq(["Customer support response time"])
  end

  it "groups records by color and sorts categories for grouped bars" do
    rows = [
      { month: "Jan", sales: 3, region: "north" },
      { month: "Feb", sales: 5, region: "north" },
      { month: "Jan", sales: 4, region: "south" }
    ]
    line = Inkplot.line(rows, x: :month, y: :sales, color: :region)
    bars = Inkplot.bar({ "Jan" => 3, "Feb" => 5 })

    expect(line.builder.series.map(&:label)).to eq(%w[north south])
    expect(line.builder.series.length).to eq(2)
    expect(bars.to_svg).to include("class=\"bar-mark\"")
    expect(bars.builder.series.first.points.map { |point| point[:x] }).to eq(%w[Jan Feb])
  end

  it "supports horizontal and stacked bars" do
    horizontal = Inkplot.bar({ "Ruby" => 42, "Go" => 20 }, horizontal: true)
    stacked = Inkplot.plot do |plot|
      plot.bar(%w[A B], [2, 3], stacked: true)
      plot.bar(%w[A B], [4, 1], stacked: true)
    end

    expect(horizontal.to_svg).to include("bar-mark")
    expect(stacked.to_svg.scan("<rect ").length).to be >= 5
  end

  describe "values on bars" do
    def bar_values(**options)
      chart = Inkplot.plot do |plot|
        yield plot if block_given?
        plot.bar(%w[A B C], options.delete(:values), show_values: true, **options)
      end
      scene = Inkplot::SceneBuilder.call(chart, width: 640, height: 360)
      marks = scene.marks
      [marks.select { |mark| mark[:class] == "bar-mark" }, marks.select { |mark| mark[:class] == "bar-value" }, scene.clip]
    end

    it "stand beyond the ends of the bars, inside the plot, in the format of the axis" do
      bars, values, clip = bar_values(values: [1500, -500, 2000]) { |plot| plot.y_axis(format: :thousands) }

      expect(values.map { |value| value[:text] }).to eq(%w[1,500 -500 2,000])
      expect(values[0][:y]).to be_within(8).of(bars[0][:y])
      expect(values[0][:y]).to be < bars[0][:y]
      expect(values[1][:y]).to be > bars[1][:y] + bars[1][:height]
      expect(values[2][:y] - 9).to be > clip[1]
    end

    it "stand beyond error bars and beside horizontal bars" do
      bars, values = bar_values(values: [10, 20, 30], error: 4)
      expect(bars[0][:y] - values[0][:y]).to be > bars[0][:height] * 0.4

      bars, values, clip = bar_values(values: [10, -20, 30], horizontal: true)
      expect(values.map { |value| value[:anchor] }).to eq(%i[start end start])
      expect(values[0][:x]).to be > bars[0][:x] + bars[0][:width]
      expect(values[1][:x]).to be < bars[1][:x]
      expect(values[2][:x] + Inkplot::TextMetrics.width("30", 11)).to be < clip[2]
    end

    it "move into bars that reach the edge of the plot" do
      bars, values, clip = bar_values(values: [10, 20, 90], color: "#000080") { |plot| plot.y_axis(max: 50) }

      expect(values[2][:y]).to be_between(clip[1], clip[1] + 20)
      expect([values[0][:fill], values[2][:fill]]).to eq(["#20242B", "#FFFFFF"])
      expect(bars.length).to eq(3)
    end

    it "stand in the parts of stacked bars and are left out where they do not fit" do
      bars, values = bar_values(values: [40, 1, 30], stacked: true)
      expect(values.map { |value| value[:text] }).to eq(%w[40 30])
      expect(values[0][:y] - 4).to be_within(1).of(bars[0][:y] + (bars[0][:height] / 2))

      expect(bar_values(values: [1, 2, 3]) { |plot| plot.y_axis(format: ->(value) { value.to_s * 20 }) }[1]).to be_empty
    end
  end

  it "stacks positive and negative bar values without crossing their baselines" do
    chart = Inkplot.plot do |plot|
      plot.bar(%w[A], [4], stacked: true)
      plot.bar(%w[A], [-2], stacked: true)
      plot.bar(%w[A], [3], stacked: true)
    end
    scene = Inkplot::SceneBuilder.call(chart, width: 640, height: 360)
    bars = scene.marks.select { |mark| mark[:type] == :rect }

    expect(bars.length).to eq(3)
    expect(bars[2][:y] + bars[2][:height]).to be_within(0.01).of(bars[0][:y])
    expect(bars[1][:y]).to be > bars[0][:y]
  end

  it "validates dimensions, vector lengths, output formats, and SVG color input" do
    expect { Inkplot.plot(width: 20) }.to raise_error(ArgumentError, /dimensions/)
    expect { Inkplot.plot { |plot| plot.line([1, 2], [1]) } }.to raise_error(ArgumentError, /same number/)
    expect { Inkplot.plot { |plot| plot.line([1], [2], color: "url(https://example.test)") } }.to raise_error(ArgumentError, /CSS color/)
    expect { Inkplot.line([1]).save("chart.jpg") }.to raise_error(ArgumentError, /\.svg or \.png/)
    expect { Inkplot.plot { |plot| plot.hline(Float::INFINITY) } }.to raise_error(ArgumentError, /finite and numeric/)
    expect { Inkplot.plot { |plot| plot.line([1], [2], color: :azur) } }.to raise_error(ArgumentError, /CSS color/)
    expect(Inkplot.line([1, 2], [2, 3], color: "SteelBlue").to_svg).to include('stroke="SteelBlue"')
    expect(Inkplot.line([1, 2], [2, 3], color: [70, 130, 180]).to_svg).to include('stroke="#4682B4"')
    expect(Inkplot.line([1, 2], [2, 3], color: [0, 0, 255, 128]).to_svg).to include('stroke="#0000FF80"')
    expect { Inkplot.line([1, 2], color: [0, 0, 256]) }.to raise_error(ArgumentError, /from 0 to 255, got \[0, 0, 256\]/)
    expect { Inkplot.line([1, 2], cap: :square) }.to raise_error(ArgumentError, /line cap/)
    expect { Inkplot.plot { |plot| plot.line([1, 2], [2, 3], width: 0) } }.to raise_error(ArgumentError, /line width/)
  end

  it "saves SVG files to the requested path" do
    chart = Inkplot.bar({ "A" => 2, "B" => 4 })
    svg = Tempfile.new(["inkplot", ".svg"])
    chart.save(svg.path)

    expect(REXML::Document.new(File.read(svg.path)).root.name).to eq("svg")
  ensure
    svg&.unlink
  end

  describe "tooltips" do
    def titles(chart) = REXML::Document.new(chart.to_svg).elements.to_a("//title").map { |title| [title.parent.attributes["class"], title.text] }

    it "names the series and the values of each mark" do
      chart = Inkplot.plot do |plot|
        plot.y_axis(format: ->(value) { { 0 => "none" }.fetch(value.to_i, "some") })
        plot.bar(["<Q1>", "Q2"], [18, 23.5], label: "North & South")
        plot.line(["<Q1>", "Q2"], [20, 21], label: "Goal")
      end

      expect(titles(chart)).to eq([["bar-mark", "North & South\n<Q1>: 18"], ["bar-mark", "North & South\nQ2: 23.5"], ["mark-line", "Goal"]])
      expect(titles(Inkplot.scatter([1, 2], [0.25, 1e20]))).to eq([["series-point", "1, 0.25"], ["series-point", "2, 1e+20"]])
      expect(titles(Inkplot.line([1, 2, 3]))).to eq([])
    end

    it "gives dates and times in full" do
      expect(titles(Inkplot.bar([Date.new(2026, 3, 1)], [5]))).to eq([["bar-mark", "2026-03-01: 5"]])
      expect(titles(Inkplot.scatter([Time.utc(2026, 3, 1), Time.utc(2026, 3, 1, 9, 30)], [5, 6])).map(&:last)).to eq(["2026-03-01, 5", "2026-03-01 09:30:00, 6"])
    end

    it "describes bins, boxes, and cells" do
      expect(titles(Inkplot.histogram([0, 1, 2, 10], bins: 3)).map(&:last)).to eq(["0 to 3.33: 3", "3.33 to 6.67: 0", "6.67 to 10: 1"])
      expect(titles(Inkplot.box({ "a" => [1, 2, 3, 4, 40] }))).to eq([["box-mark", "a\nmedian 3\nbox 2 to 4\nwhiskers 1 to 4"], ["box-outlier", "a: 40"]])
      heatmap = Inkplot.heatmap({ "cat" => { "dog" => 7 } }, format: ->(value) { "#{value.to_i}x" })
      expect(titles(heatmap)).to eq([["heatmap-cell", "cat, dog: 7x"], [nil, "cat, dog: 7x"]])
      expect { Inkplot.histogram([-1e308, 1e308]).to_svg }.not_to raise_error
    end
  end

  it "stacks areas and closes the gap where one has no value" do
    chart = Inkplot.plot(width: 640, height: 360) do |plot|
      plot.y_axis(min: 0, max: 10)
      plot.area([1, 2, 3], [2, 4, 3], label: "a", stacked: true)
      plot.area([3, 1], [5, 1], label: "b", stacked: true)
    end
    paths = REXML::Document.new(chart.to_svg).elements.to_a("//path[@class='mark-area']").map do |path|
      path.attributes["d"].scan(/[-\d.]+/).map(&:to_f).each_slice(2).map { |x, y| [x, (326 - y) / 30.8] }
    end
    left, middle, right = paths.first.first(3).map(&:first)

    expect(paths.map { |path| path.map { |x, y| [[left, middle, right].index(x), y.round(1)] } }).to eq(
      [[[0, 2], [1, 4], [2, 3], [2, 0], [1, 0], [0, 0]], [[0, 3], [1, 4], [2, 8], [2, 3], [1, 4], [0, 2]]]
    )
  end

  it "fills bands in the color of the next mark and breaks them at missing values" do
    records = [{ day: 1, min: 2, max: 8 }, { day: 2, min: 7, max: 3 }, { day: 3, min: nil, max: 9 }, { day: 4, min: 1, max: 20 }]
    chart = Inkplot.plot do |plot|
      plot.line([1, 4], [5, 5])
      plot.band(records, x: :day, low: :min, high: :max)
      plot.line([1, 4], [6, 6])
    end
    marks = Inkplot::SceneBuilder.call(chart, width: 640, height: 360).marks
    lone, band = marks.select { |mark| mark[:class].end_with?("band") }.sort_by { |mark| mark[:class] }

    expect([band[:fill], lone[:stroke]].uniq).to eq([marks.last[:stroke]])
    expect(band[:points].map(&:first)).to eq(band[:points].map(&:first).then { |xs| xs.first(2) + xs.first(2).reverse })
    expect([band[:points].length, lone[:points].length]).to eq([4, 2])
    top, bottom = band[:points].values_at(1, 2).map(&:last)
    expect(top).to be < bottom
    expect(Inkplot.plot { |plot| plot.band([1, 2], [0, 40], [50, 60]) }.to_image.width).to eq(640)
    expect { Inkplot.plot { |plot| plot.band([1, 2], [0, 40]) } }.to raise_error(ArgumentError, /low and high/)
    expect { Inkplot.plot { |plot| plot.band(records, x: :day, low: :min, high: :top) } }.to raise_error(ArgumentError, /no column :top/)
  end

  describe "shares of a sum" do
    let(:rows) { [["Mon", "Web", 30], ["Mon", "Api", 10], ["Tue", "Web", 5], ["Tue", "Api", 0], ["Wed", "Web", 1], ["Wed", "Api", 999]].map { |day, source, count| { day:, source:, count: } } }

    it "fill the whole height with stacked: :percent" do
      scene = Inkplot.bar(rows, x: :day, y: :count, color: :source, stacked: :percent, show_values: true).scene(width: 640, height: 360)
      bars = scene.marks.select { |mark| mark[:class] == "bar-mark" }
      heights = bars.map { |bar| bar[:height].round(6) }
      top, bottom = scene.clip.values_at(1, 3)

      expect(heights.first(3).zip(heights.last(3)).map(&:sum)).to all(be_within(0.001).of(bottom - top))
      expect(heights[0]).to be_within(0.001).of((bottom - top) * 0.75)
      expect(bars[0][:title]).to eq("Web\nMon: 30 (75%)")
      expect(bars[2][:title]).to eq("Web\nWed: 1 (<1%)")
      expect(scene.marks.select { |mark| mark[:class] == "bar-value" }.map { |mark| mark[:text] }).to eq(%w[75% 100% 25% 100%])
      expect(scene.elements.filter_map { |element| element[:text] }).to include("0%", "50%", "100%")
    end

    it "work for horizontal bars and for areas" do
      bars = Inkplot.bar(rows, x: :day, y: :count, color: :source, stacked: :percent, horizontal: true).scene(width: 640, height: 360)
      expect(bars.marks.select { |mark| mark[:class] == "bar-mark" }.map { |bar| bar[:x] + bar[:width] }.max).to be_within(0.001).of(bars.clip[2])

      areas = Inkplot.plot do |plot|
        plot.area([1, 2, 3], [2, 4, 0], stacked: :percent)
        plot.area([1, 3], [6, 0], stacked: :percent)
      end
      expect(areas.to_svg).to include(">100%<")
      narrow = Inkplot.plot do |plot|
        plot.y_axis(max: 0.02)
        plot.area([1, 2], [1, 2], stacked: :percent)
        plot.area([1, 2], [99, 98], stacked: :percent)
      end
      expect(narrow.to_svg).to include(">0.5%<", ">1.5%<")
    end

    it "need values of 0 or more, and all stacked marks" do
      expect { Inkplot.bar(%w[A], [-1], stacked: :percent).to_svg }.to raise_error(ArgumentError, /0 or more/)
      expect { Inkplot.bar(%w[A], [1], stacked: :share) }.to raise_error(ArgumentError, /true, false, or :percent/)
      mixed = Inkplot.plot do |plot|
        plot.bar(%w[A], [1], stacked: true)
        plot.bar(%w[A], [1], stacked: :percent)
      end
      expect { mixed.to_svg }.to raise_error(ArgumentError, /all stacked marks/)
    end
  end

  it "makes room for the sum of stacked areas" do
    areas = Inkplot.plot { |plot| 3.times { plot.area([1, 2], [30, 40], stacked: true) } }

    expect(areas.to_svg).to include(">150</text>")
  end

  it "groups areas and bars by a column of the records" do
    rows = [%w[Mon Web], %w[Mon Api], %w[Tue Web], %w[Tue Api]].each_with_index.map { |(day, source), index| { day:, source:, count: index + 1 } }

    %i[area bar].each do |mark|
      expected = Inkplot.plot do |plot|
        plot.public_send(mark, %w[Mon Tue], [1, 3], label: "Web", stacked: true)
        plot.public_send(mark, %w[Mon Tue], [2, 4], label: "Api", stacked: true)
      end
      expect(Inkplot.public_send(mark, rows, x: :day, y: :count, color: :source, stacked: true).to_svg).to eq(expected.to_svg)
      expect(Inkplot.public_send(mark, rows.first(1), x: :day, y: :count, color: "red").to_svg).to include('fill="red"')
    end
  end

  it "builds valid SVG gallery examples" do
    require_relative "../examples/gallery"

    charts = InkplotGallery.charts
    expect(charts.length).to eq(27)
    expect(charts.map { |_, chart| REXML::Document.new(chart.to_svg).root.name }.uniq).to eq(["svg"])
    charts.each do |name, chart|
      expect(File.read(File.join(__dir__, "../examples/gallery/#{name}.svg"))).to eq(chart.to_svg)
    end
  end

  it "draws horizontal bars inside their category bands" do
    chart = Inkplot.plot do |plot|
      plot.bar(%w[A B], [1, 2], horizontal: true)
      plot.bar(%w[A B], [2, 1], horizontal: true)
    end
    bars = REXML::XPath.match(REXML::Document.new(chart.to_svg), "//*[@class='bar-mark']").map do |bar|
      %w[y height].map { |name| bar.attributes[name].to_f }
    end
    spans = bars.map { |y, height| [y, y + height] }.sort

    expect(bars.map(&:last)).to all(be > 10)
    expect(spans.each_cons(2).all? { |first, second| first.last <= second.first }).to be(true)
  end

  it "keeps numeric axes when values are missing" do
    chart = Inkplot.line([1, 2, Float::NAN, 4, 5], [2, nil, 40, 30, 10])

    expect(tick_labels(chart, "end")).to eq(%w[0 10 20 30 40])
    expect(tick_labels(chart, "middle")).to eq(%w[1 2 3 4 5])
    expect(Inkplot.bar({ "a" => 1, "b" => nil, "c" => 3 }).to_svg.scan("bar-mark").length).to eq(2)
  end

  it "draws bars and histograms on a logarithmic value axis" do
    vertical = Inkplot.plot do |plot|
      plot.y_axis(scale: :log)
      plot.bar(%w[A B], [10, 1000])
    end
    horizontal = Inkplot.plot do |plot|
      plot.x_axis(scale: :log)
      plot.bar(%w[A B], [10, 1000], horizontal: true)
    end
    histogram = Inkplot.plot do |plot|
      plot.y_axis(scale: :log)
      plot.histogram([0, 0, 0, 0, 5], bins: [0, 2, 4, 6])
    end

    expect(mark_sizes(vertical, "bar-mark", "height").each_cons(2).all? { |small, large| small.positive? && large > small }).to be(true)
    expect(mark_sizes(horizontal, "bar-mark", "width").each_cons(2).all? { |small, large| small.positive? && large > small }).to be(true)
    expect(mark_sizes(histogram, "histogram-mark", "height")).to match([be_positive, be_positive])
  end

  it "uses dates as bar categories and rejects numeric bar category axes" do
    dates = [Date.new(2026, 1, 1), Date.new(2026, 2, 1)]
    chart = Inkplot.plot do |plot|
      plot.bar(dates, [1, 2])
      plot.line(dates, [2, 1])
    end

    expect(tick_labels(chart, "middle")).to eq(%w[2026-01-01 2026-02-01])
    expect do
      Inkplot.plot do |plot|
        plot.x_axis(type: :time)
        plot.bar(dates, [1, 2])
      end.to_svg
    end.to raise_error(ArgumentError, /band scale/)
  end

  it "removes characters that XML cannot represent" do
    svg = Inkplot.line([1, 2], title: "a\u0000b\u001Bc\uFFFEd").to_svg

    expect(REXML::Document.new(svg).to_s).to include(">abcd<")
  end

  it "labels very large ticks in scientific notation" do
    expect(tick_labels(Inkplot.line([1e300, 3e300]), "end")).to eq(%w[1e+300 1.5e+300 2e+300 2.5e+300 3e+300])
  end

  it "applies a series color given with vector data" do
    expect(Inkplot.line([1, 2], color: "#123456").to_svg).to include('stroke="#123456"')
    expect(Inkplot.scatter([1, 2], [3, 4], color: "#123456").to_svg).to include('fill="#123456"')
  end

  it "extends the y axis to horizontal rules" do
    chart = Inkplot.plot do |plot|
      plot.line([1, 2, 3])
      plot.hline(50, label: "limit")
    end

    expect(tick_labels(chart, "end")).to eq(%w[0 20 40 60])
  end

  it "accepts bar values as arrays and as named record columns" do
    expected = Inkplot.bar({ "Ruby" => 42, "Go" => 20 }).to_svg
    records = [{ id: 1, lang: "Ruby", stars: 42 }, { id: 2, lang: "Go", stars: 20 }]

    expect(Inkplot.bar(%w[Ruby Go], [42, 20]).to_svg).to eq(expected)
    expect(Inkplot.bar(records, x: :lang, y: :stars).to_svg).to eq(expected)
    expect(Inkplot.bar(%w[Ruby Go], [42, 20], horizontal: true).to_svg).to eq(Inkplot.bar({ "Ruby" => 42, "Go" => 20 }, horizontal: true).to_svg)
    expect { Inkplot.bar(%w[Ruby Go], [42]) }.to raise_error(ArgumentError, /same number/)
  end

  it "reads the named columns of records in the builder" do
    rows = [{ day: 1, cost: 5, revenue: 9 }, { day: 2, cost: 6, revenue: 12 }]

    %i[line scatter area step bar].each do |mark|
      chart = Inkplot.plot { |plot| plot.public_send(mark, rows, x: :day, y: :revenue) }
      expect(chart.builder.series.first.points.map { |point| point.values_at(:x, :y) }).to eq([[1, 9.0], [2, 12.0]])
    end
  end

  it "rejects options that a mark or chart does not have" do
    expect { Inkplot.line([1, 2], [3, 4], radius: 3, lable: "a") }.to raise_error(ArgumentError, /line has no option :radius, :lable; it takes label, color, dash/)
    expect { Inkplot.plot { |plot| plot.area([1, 2], [3, 4], dash: true) } }.to raise_error(ArgumentError, /area has no option :dash/)
    expect { Inkplot.plot(widht: 300) }.to raise_error(ArgumentError, /widht/)
  end

  it "names the columns when the data do not have the one asked for" do
    rows = [{ day: 1 }, { day: 2, "revenue" => 12 }]

    expect(Inkplot.line(rows, x: "day", y: :revenue).to_svg).to include("lone-point")
    expect { Inkplot.line(rows, x: :day, y: :revenu) }.to raise_error(ArgumentError, "the data have no column :revenu; the columns are :day")
    expect { Inkplot.bar(CSV.parse("a,b\n1,2", headers: true), x: "date", y: "b") }.to raise_error(ArgumentError, /no column "date"; the columns are "a", "b"/)
  end

  it "draws error bars at the ends of each interval and makes room for them" do
    chart = Inkplot.plot do |plot|
      plot.y_axis(min: 0, max: 10)
      plot.bar(%w[A B C], [4, 6, 5], error: [1, [2, 3], nil])
    end
    # The plot is 308 pixels high for ten units and ends at 326.
    expect(error_spans(chart)).to eq([[172.0, 233.6], [48.8, 202.8]])

    expect(tick_labels(Inkplot.line([1, 2, 3], error: 4), "end")).to eq(%w[-5 0 5 10])
    expect(tick_labels(Inkplot.bar({ "a" => 9 }, error: 3, horizontal: true), "middle")).to include("15")
    expect(error_spans(Inkplot.scatter([1, 2, nil], error: [0.5, 0.5, 0.5])).length).to eq(2)
  end

  it "reads errors from records, tables of columns, and arrays" do
    rows = [{ lib: "a", mean: 3, "sd" => 1 }, { lib: "b", mean: 5, "sd" => 2 }]
    expected = Inkplot.bar(%w[a b], [3, 5], error: [1, 2]).to_svg

    expect(Inkplot.bar(rows, x: :lib, y: :mean, error: :sd).to_svg).to eq(expected)
    expect(Inkplot.bar({ lib: %w[a b], mean: [3, 5], sd: [1, 2] }, x: :lib, y: :mean, error: :sd).to_svg).to eq(expected)
    expect(Inkplot.plot { |plot| plot.bar(rows, error: "sd") }.to_svg).to eq(expected)
    grouped = Inkplot.line(rows.flat_map { |row| [row.merge(x: 1), row.merge(x: 2)] }, x: :x, y: :mean, color: :lib, error: :sd)
    expect(grouped.builder.series.map { |item| item.points.map { |point| point.values_at(:low, :high) }.uniq }).to eq([[[2, 4]], [[3, 7]]])
  end

  it "rejects errors that do not fit the data or the mark" do
    expect { Inkplot.line([1, 2], error: [1]) }.to raise_error(ArgumentError, /one value for each point/)
    expect { Inkplot.line([1, 2], error: -1) }.to raise_error(ArgumentError, /negative/)
    expect { Inkplot.plot { |plot| plot.bar(%w[a], [1], error: 1, stacked: true) } }.to raise_error(ArgumentError, /stacked/)
    expect { Inkplot.plot { |plot| plot.area([1, 2], error: 1) } }.to raise_error(ArgumentError, /line, scatter, or bar/)
  end

  it "stops error bars at the edge of the plot" do
    chart = Inkplot.plot do |plot|
      plot.x_axis(min: 1, max: 3)
      plot.y_axis(min: 0, max: 10)
      plot.scatter([1, 2, 3, 4], [5, 9, 20, 5], error: 3)
    end
    paths = error_paths(chart)

    # A stem and two caps, then a stem that leaves the plot with one cap.
    expect(paths.length).to eq(5)
    expect(paths.flatten(1).map(&:last).minmax).to eq([18.0, 264.4])

    log = Inkplot.plot do |plot|
      plot.y_axis(scale: :log, min: 1, max: 100)
      plot.scatter([1, 2], [10, 10], error: [[20, 0], nil])
    end
    expect { expect(error_paths(log).first.map(&:last)).to eq([172.0, 326.0]) }.to output(/log axis/).to_stderr
  end

  it "summarizes each category as a box with whiskers and outliers" do
    values = [30, 1, 2, 3, 4, 5, 6, 7, 8]
    chart = Inkplot.plot do |plot|
      plot.y_axis(min: 0, max: 40)
      plot.box({ "a" => values, "b" => [nil, Float::NAN], "c" => [5] })
    end
    document = REXML::Document.new(chart.to_svg)
    value = ->(y) { ((326 - y) * 40 / 308).round(1) }
    path_values = ->(name) { REXML::XPath.match(document, "//*[@class='#{name}']").map { |path| path.attributes["d"].scan(/[\d.]+ ([\d.]+)/).flatten.map { |y| value.call(y.to_f) }.uniq.sort } }
    outliers = REXML::XPath.match(document, "//*[@class='box-outlier']").map { |circle| value.call(circle.attributes["cy"].to_f) }

    expect(path_values.call("box-mark")).to eq([[3, 7], [5]])
    expect(path_values.call("box-median")).to eq([[5], [5]])
    expect(path_values.call("box-whisker").flatten.minmax).to eq([1, 8])
    expect(outliers).to eq([30])
    expect(tick_labels(chart, "middle")).to eq(%w[a b c])
  end

  it "builds box plots from hashes, arrays, and records, side by side and horizontal" do
    lists = { "a" => [1, 2, 3], "b" => [2, 4, 9] }
    records = lists.flat_map { |name, values| values.map { |value| { id: 0, name:, ms: value } } }
    expected = Inkplot.box(lists).to_svg

    expect(Inkplot.box(lists.keys, lists.values).to_svg).to eq(expected)
    expect(Inkplot.box(records, x: :name, y: :ms).to_svg).to eq(expected)
    expect { Inkplot.box([1, 2, 3]) }.to raise_error(ArgumentError, /hash of value lists/)
    expect { Inkplot.box(%w[a], [[1], [2]]) }.to raise_error(ArgumentError, /same number/)

    grouped = Inkplot.plot { |plot| 2.times { |index| plot.box(lists, label: "run #{index}") } }
    spans = REXML::XPath.match(REXML::Document.new(grouped.to_svg), "//*[@class='box-mark']").map { |box| box.attributes["d"].scan(/([\d.]+) [\d.]+/).flatten.map(&:to_f).minmax }
    expect(spans.sort.each_cons(2).all? { |left, right| left.last < right.first }).to be(true)

    sideways = Inkplot.box(lists, horizontal: true)
    expect(tick_labels(sideways, "end")).to eq(%w[a b])
    expect(tick_labels(sideways, "middle")).to eq(%w[0 2 4 6 8 10])
  end

  it "draws a heatmap with one shaded cell for each value, from the first row down" do
    table = { "cat" => { "cat" => 50, "dog" => 0 }, "dog" => { "cat" => 10, "dog" => nil } }
    chart = Inkplot.heatmap(table, color: "#000000")
    document = REXML::Document.new(chart.to_svg)
    cells = REXML::XPath.match(document, "//*[@class='heatmap-cell']").map { |cell| [cell.attributes["x"].to_f, cell.attributes["y"].to_f, cell.attributes["fill"]] }
    values = REXML::XPath.match(document, "//*[@class='series-marks']//*[local-name()='text']").map(&:text)

    expect(cells.map(&:last)).to eq(%w[#000000 #EBEBEB #BCBCBC])
    expect(cells[0][0]).to eq(cells[2][0])
    expect(cells[0][0]).to be < cells[1][0]
    expect(cells[0][1]).to eq(cells[1][1])
    expect(cells[0][1]).to be < cells[2][1]
    expect(values).to eq(%w[50 0 10])
    expect(tick_labels(chart, "end")).to eq(%w[dog cat])

    records = table.flat_map { |row, columns| columns.map { |column, count| { actual: row, guess: column, count: } } }
    expect(Inkplot.heatmap(records, x: :guess, y: :actual, value: :count, color: "#000000").to_svg).to eq(chart.to_svg)
  end

  it "orders heatmap rows, formats the values, and leaves out text that does not fit" do
    records = (0...80).map { |index| { week: index, day: %w[Tue Mon][index % 2], count: index } }
    draw = lambda do |data|
      Inkplot.plot do |plot|
        plot.y_axis(order: %w[Mon Tue Wed])
        plot.heatmap(data, x: :week, y: :day, value: :count, format: ->(value) { "#{value.to_i}x" })
      end
    end
    texts = ->(chart) { REXML::XPath.match(REXML::Document.new(chart.to_svg), "//*[local-name()='text']").map(&:text) }

    expect(tick_labels(draw.call(records), "end").first(2)).to eq(%w[Tue Mon])
    expect(texts.call(draw.call(records)).grep(/x/)).to eq(%w[0x 79x])
    expect(texts.call(draw.call(records.first(3))).grep(/x/)).to eq(%w[0x 2x 0x 1x 2x])
    expect(texts.call(draw.call(records.first(1))).grep(/x/)).to eq(%w[0x 0x 0x])
  end

  it "rejects heatmaps that cannot be drawn" do
    table = { "a" => { "b" => 1 } }
    [[1, 2], { "a" => 1 }, {}, [{ x: 1, y: 2 }]].each { |data| expect { Inkplot.heatmap(data) }.to raise_error(ArgumentError, /hash of rows/) }
    expect { Inkplot.heatmap({ "a" => { "b" => nil } }) }.to raise_error(ArgumentError, /finite numeric value/)
    repeated = [{ x: 1, y: 2, n: 3 }, { x: 1, y: 2, n: 4 }]
    expect { Inkplot.heatmap(repeated, x: :x, y: :y, value: :n) }.to raise_error(ArgumentError, /more than one value for x 1 and y 2/)
    expect { Inkplot.plot { |plot| plot.heatmap(table).line([1, 2]) } }.to raise_error(ArgumentError, /cannot share/)
    expect { Inkplot.plot { |plot| plot.line([1, 2]).heatmap(table) } }.to raise_error(ArgumentError, /cannot share/)
    expect { Inkplot.plot { |plot| plot.x_axis(scale: :log) && plot.heatmap(table) }.to_svg }.to raise_error(ArgumentError, /band scale/)
  end

  it "draws points on the edge of the plot whole and leaves out those outside" do
    chart = Inkplot.plot do |plot|
      plot.x_axis(min: 0, max: 10)
      plot.scatter([0, 5, 10, 11, -1], [0, 5, 10, 5, 5])
      plot.line([0, 10], [0, 10])
    end
    document = REXML::Document.new(chart.to_svg)
    circles = REXML::XPath.match(document, "//*[local-name()='circle']")
    clipped = REXML::XPath.match(document, "//*[local-name()='g'][@clip-path]//*[local-name()='path' or local-name()='circle']")

    expect(circles.length).to eq(3)
    expect(clipped.map(&:name)).to eq(["path"])
  end

  it "puts dots with tooltips on the values of lines and steps" do
    %i[line step].each do |mark|
      svg = ->(**options) { Inkplot.plot { |plot| plot.public_send(mark, %w[a b c d], [1, 5, nil, 4], label: "Visits", **options) }.to_svg }

      expect(svg.call).not_to include("line-point")
      expect(svg.call(points: true).scan("line-point").size).to eq(2)
      expect(svg.call(points: true)).to match(%r{<circle class="line-point"[^>]*><title>Visits\nb: 5</title></circle>})
      expect(svg.call(points: true).scan("lone-point").size).to eq(1)
    end
  end

  it "writes the labels of colored parts inside of them, and draws an area with one position as points" do
    require "glyphic"
    marks = Inkplot.plot do |plot|
      plot.line([0, 10], [0, 100])
      plot.vspan(2..4, label: "warm")
      plot.hspan(20..40, label: "goal")
      plot.vspan(6..7)
    end.scene(width: 400, height: 300).marks
    spans = marks.select { |mark| mark[:class] == "span" }.map { |mark| mark[:points].transpose.map(&:minmax) }
    labels = marks.select { |mark| %w[warm goal].include?(mark[:text]) }
    expect([spans.length, labels.map { |mark| mark[:text] }]).to eq([3, %w[warm goal]])
    spans.zip(labels).first(2).each do |((left, right), (top, bottom)), label|
      width = Glyphic.default.text_width(label[:text]) * 11 / 12.0
      expect(label[:anchor] == :start ? [label[:x], label[:x] + width] : [label[:x] - width, label[:x]]).to all(be_between(left, right))
      expect([label[:y] - 9, label[:y]]).to all(be_between(top, bottom))
    end

    stacked = Inkplot.plot { |plot| [3, 4].each { |value| plot.area(["a"], [value], stacked: true) } }
    expect(stacked.to_svg.scan("lone-point").size).to eq(2)
    expect(Inkplot.pie({ "a" => 999, "b" => 1 }).to_svg).to include("(<1%)").or include("(&lt;1%)")
  end

  it "draws scatter points with a chosen radius" do
    radii = ->(chart) { REXML::XPath.match(REXML::Document.new(chart.to_svg), "//*[@class='series-point']").map { |point| point.attributes["r"] } }
    expect(radii.call(Inkplot.scatter([1, 2], [3, 4], radius: 1.5))).to eq(%w[1.5 1.5])
    expect(radii.call(Inkplot.plot { |plot| plot.scatter([1, 2], [3, 4], size: [1, 9], radius: 2) })).to eq(%w[2 7])
    expect(radii.call(Inkplot.scatter([1, 2], [3, 4]))).to eq(%w[4 4])
    [0, -1, "wide", Float::NAN].each { |radius| expect { Inkplot.scatter([1], [1], radius:) }.to raise_error(ArgumentError, /point radius/) }
  end

  it "keeps a right-hand legend beside the plot area" do
    %i[top_right bottom_right right left].each do |position|
      chart = Inkplot.plot do |plot|
        2.times { |index| plot.line([1, 2, 3], [index, 4, 5], label: "Region number #{index}") }
        plot.legend(position:)
      end
      scene = Inkplot::SceneBuilder.call(chart, width: 640, height: 360)
      swatches = scene.elements.select { |element| element[:type] == :line && element[:width] == 2 }
      labels = scene.elements.select { |element| element[:text].to_s.start_with?("Region") }

      expect(swatches.map { |swatch| swatch[:points][0][0] }.min).to be > scene.clip[2]
      expect(labels.map { |label| label[:x] + Inkplot::TextMetrics.width(label[:text], 11) }.max).to be < 640
    end
  end

  it "draws a legend within the plot on top of the marks" do
    svg = lambda do |position|
      Inkplot.plot do |plot|
        2.times { |index| plot.bar(%w[a b c], [9, 9, 9], label: "part #{index}", stacked: true) }
        plot.legend(position:)
      end.to_svg
    end
    %i[top_left top bottom_left bottom].each do |position|
      last_bar = svg.call(position).rindex("bar-mark")
      expect([svg.call(position).index("legend-background"), svg.call(position).index(">part 0</text>")]).to all(be > last_bar)
    end
    expect(svg.call(:top_right)).not_to include("legend-background")
  end

  it "shortens names of axes that do not fit" do
    long = "a name that goes on " * 20
    chart = Inkplot.plot(width: 300, height: 200) do |plot|
      plot.line([1, 2], [3, 4])
      plot.line([1, 2], [300, 400], axis: :y2)
      plot.x_axis(label: long)
      plot.y_axis(label: long)
      plot.y2_axis(label: "short")
    end
    names = chart.to_svg.scan(%r{>(a name[^<]*|short)</text>}).flatten
    expect(names.length).to eq(3)
    expect(names.last).to eq("short")
    names.first(2).zip([300, 200]) do |name, room|
      expect(name).to end_with("...")
      expect(Inkplot::TextMetrics.width(name, 11)).to be_between(room / 2, room)
    end
  end

  it "shows the values of horizontal bars as long as the rows have room for them" do
    values = ->(rows) { Inkplot.plot(width: 460, height: 280) { |plot| plot.bar((1..rows).map { |row| "row #{row}" }, [5.5] * rows, horizontal: true, show_values: true) }.to_svg.scan(">5.5</text>").size }
    expect([values.call(16), values.call(40)]).to eq([16, 0])
  end

  it "centers a legend at the top or bottom of the plot area" do
    %i[top bottom].each do |position|
      chart = Inkplot.plot(width: 300, height: 160) do |plot|
        2.times { |index| plot.line([1, 2, 3], [index, 4, 5], label: "Region #{index}") }
        plot.legend(position:)
      end
      scene = Inkplot::SceneBuilder.call(chart, width: 300, height: 160)
      left, top, right, bottom = scene.clip
      labels = scene.elements.select { |element| element[:text].to_s.start_with?("Region") }

      expect(labels.map { |label| label[:x] }).to all(be_between(left, right - Inkplot::TextMetrics.width("Region 0", 11)))
      expect(labels.map { |label| label[:y] }).to all(position == :top ? be_between(top, 90) : be_between(90, bottom))
    end
  end

  it "loads without warnings" do
    library = File.expand_path("../lib", __dir__)
    output, = Open3.capture2e(RbConfig.ruby, "-w", "-I", library, "-e", "require 'inkplot'; print Inkplot.bar({ '<a>' => 1 }).to_svg[/&lt;a&gt;/]")
    expect(output).to end_with("&lt;a&gt;")
    expect(output).not_to include(library)
  end

  it "draws a point without neighbors as a dot" do
    dots = ->(chart) { REXML::XPath.match(REXML::Document.new(chart.to_svg), "//circle").length }

    expect(dots.call(Inkplot.line([5]))).to eq(1)
    expect(dots.call(Inkplot.line([1, nil, 3, nil, 5, 6]))).to eq(2)
    expect(dots.call(Inkplot.line([1, nil, 3], gaps: :connect))).to eq(0)
    expect(dots.call(Inkplot.plot { |plot| plot.area([4]) })).to eq(1)
    expect(dots.call(Inkplot.plot { |plot| plot.step([4]) })).to eq(1)
  end

  it "labels both ends of linear axes" do
    chart = Inkplot.line([2019, 2021, 2024], [-1500, 200, 1200])
    expect(tick_labels(chart, "end")).to eq(%w[-2000 -1000 0 1000 2000])
    expect(tick_labels(chart, "middle")).to eq(%w[2018 2020 2022 2024])

    limited = Inkplot.plot do |plot|
      plot.y_axis(min: 15, max: 95)
      plot.line([20, 90])
    end
    expect(tick_labels(limited, "end")).to eq(%w[20 40 60 80])
  end

  it "formats axis ticks with a callable" do
    chart = Inkplot.plot do |plot|
      plot.x_axis(format: ->(quarter) { "FY #{quarter}" })
      plot.y_axis(format: ->(value) { "$#{value.round}k" })
      plot.line(%w[Q1 Q2], [10, 30])
    end

    expect(tick_labels(chart, "middle")).to eq(["FY Q1", "FY Q2"])
    expect(tick_labels(chart, "end")).to eq(%w[$10k $15k $20k $25k $30k])
    expect { Inkplot.plot { |plot| plot.y_axis(format: "%d") } }.to raise_error(ArgumentError, /format/)
  end

  it "writes large numbers short with format: :compact" do
    values = [0, 0.25, 999.5, 1000, 999_950, 999_999.9, 1_234_567, -4_000_000_000, 2.5e12, 1e15, "Q1"]
    expect(values.map(&Inkplot::Ticks.method(:compact_label))).to eq(%w[0 0.25 999.5 1k 999.95k 1M 1.235M -4B 2.5T 1000T Q1])

    chart = Inkplot.plot { |plot| plot.y_axis(format: :compact).then { plot.bar(%w[a b], [1.2e9, 4e9]) } }
    expect(tick_labels(chart, "end")).to eq(%w[0 1B 2B 3B 4B])
  end

  it "draws translucent points that add up where they overlap" do
    points = [[0, 1.5, 2.5, 2.5, 4], [0, 1.5, 2.5, 2.5, 4]]
    chart = Inkplot.scatter(*points, radius: 6, opacity: 0.5, color: "#000000", width: 200, height: 160)
    circles = REXML::Document.new(chart.to_svg).get_elements("//circle")
    image = chart.to_image
    one, two = circles.values_at(1, 2).map { |circle| image[circle.attributes["cx"].to_i, circle.attributes["cy"].to_i][0] }

    expect(circles.map { |circle| %w[fill-opacity stroke].map { |name| circle.attributes[name] } }).to eq([["0.5", "none"]] * 5)
    expect(one).to be_within(15).of(127)
    expect(two).to be_within(10).of(64)
    expect(Inkplot.scatter(*points).to_svg).not_to include("fill-opacity")
    [0, 1.5, -1, "x"].each { |opacity| expect { Inkplot.scatter(*points, opacity: opacity) }.to raise_error(ArgumentError, /point opacity/) }
  end

  it "draws the line that fits scatter points best" do
    lines = lambda do |chart|
      REXML::Document.new(chart.to_svg).elements.to_a("//*[@class='trend-line']")
    end
    rows = [[0, 1, "a"], [1, 3, "a"], [2, 5, "a"], [0, 0, "b"], [1, 3, "b"], [2, 0, "b"], [9, nil, "b"]].map { |x, y, kind| { x: x, y: y, kind: kind } }
    chart = Inkplot.scatter(rows, x: :x, y: :y, color: :kind, trend: true)
    expect(lines.call(chart).map { |line| line.to_s[%r{<title>(.*?)</title>}m, 1] }).to eq(["a\nTrend (R² 1.0)", "b\nTrend (R² 0.0)"])

    ends = lambda do |plot, index|
      Inkplot::SceneBuilder.call(plot, width: 640, height: 360).marks.select { |mark| mark[:class] == "trend-line" }.fetch(index)[:points].map { |x, y| [x.round(3), y.round(3)] }
    end
    reference = Inkplot.plot do |plot|
      plot.scatter([0, 1, 2], [1, 3, 5])
      plot.scatter([0, 2], [1, 1], trend: true)
    end
    expect(ends.call(Inkplot.scatter([0, 1, 2], [1, 3, 5], trend: true), 0)).to eq(
      Inkplot::SceneBuilder.call(reference, width: 640, height: 360).marks.select { |mark| mark[:class] == "series-point" }.values_at(0, 2).map { |mark| [mark[:cx].round(3), mark[:cy].round(3)] }
    )
    expect(ends.call(reference, 0).map(&:last).uniq.length).to eq(1)

    power = Inkplot.plot do |plot|
      plot.x_axis(scale: :log)
      plot.y_axis(scale: :log)
      plot.scatter([1, 10, 100], [2, 200, 20_000], trend: true)
    end
    expect(power.to_svg).to include("Trend (R² 1.0)")
    [[[3, 3], [1, 2]], [[1], [1]]].each { |values| expect(lines.call(Inkplot.scatter(*values, trend: true))).to be_empty }
    expect { Inkplot.scatter(%w[a b], [1, 2], trend: true).to_svg }.to raise_error(ArgumentError, /numbers or dates/)
  end

  it "formats thousands and percentages by name" do
    label = Inkplot::Ticks.method(:thousands_label)
    expect([0, 999, 1000.0, -1_234_567, 1234.5678, 0.0001, 2e18].map(&label)).to eq(%w[0 999 1,000 -1,234,567 1,234.5678 0.0001 2e+18])
    expect([0.425, 1, -0.07, 12.5].map(&Inkplot::Ticks.method(:percent_label))).to eq(%w[42.5% 100% -7% 1,250%])

    chart = Inkplot.plot do |plot|
      plot.y_axis(format: :thousands)
      plot.y2_axis(format: :percent)
      plot.bar(%w[Q1 Q2], [1_200_000, 1_900_000])
      plot.line(%w[Q1 Q2], [0.1, 0.3], axis: :y2)
    end
    expect(tick_labels(chart, "end")).to include("1,000,000")
    expect(tick_labels(chart, "start", size: 11)).to include("20%")
    expect(Inkplot.heatmap({ "a" => { "b" => 0.5 } }, format: :percent).to_svg).to include("50%")
    expect { Inkplot.plot { |plot| plot.y_axis(format: :money) } }.to raise_error(ArgumentError, /:thousands, :percent/)
  end

  it "draws marks with axis: :y2 on a second scale with its own ticks and label" do
    chart = Inkplot.plot do |plot|
      plot.y_axis(label: "Temperature", min: 0, max: 30)
      plot.y2_axis(label: "Rain", min: 0, max: 300, format: ->(value) { "#{value.round} mm" })
      plot.bar(%w[May Jun], [150, 300], label: "Rain", axis: :y2)
      plot.line(%w[May Jun], [15, 30], label: "Temperature")
    end
    document = REXML::Document.new(chart.to_svg)
    bars = REXML::XPath.match(document, "//*[@class='bar-mark']")
    line = REXML::XPath.match(document, "//*[@class='mark-line']").last.attributes["d"].scan(/[\d.]+/).map(&:to_f).each_slice(2).to_a
    titles = REXML::XPath.match(document, "/svg/text[@transform][@font-size='11']").map(&:text)

    expect(tick_labels(chart, "end")).to eq(%w[0 10 20 30])
    expect(tick_labels(chart, "start", size: 11)).to eq(["0 mm", "100 mm", "200 mm", "300 mm", "Rain", "Temperature"])
    expect(bars.map { |bar| bar.attributes["y"].to_f }).to eq(line.map(&:last))
    expect(titles).to eq(%w[Temperature Rain])
  end

  it "keeps the right axis, its label, and a legend beside the plot apart" do
    chart = Inkplot.plot do |plot|
      plot.y2_axis(label: "Bytes")
      plot.line([1, 2], [1, 2], label: "Count")
      plot.line([1, 2], [1_000_000, 2_000_000], label: "Size", axis: :y2)
    end
    texts = REXML::XPath.match(REXML::Document.new(chart.to_svg), "/svg/text")
    place = ->(text) { texts.find { |element| element.text == text }.attributes["x"].to_f }

    expect(place["Bytes"] - 11).to be > place["2000000"] + Inkplot::TextMetrics.width("2000000", 11)
    expect(place["Count"] - 22).to be > place["Bytes"]
    expect(place["Count"] + Inkplot::TextMetrics.width("Count", 11)).to be < 640
  end

  it "turns axes around" do
    marks = lambda do |type, &block|
      svg = REXML::Document.new(Inkplot.plot { |plot| block.call(plot) }.to_svg)
      svg.get_elements("//*[@class='#{type}']").map { |mark| %w[x y width height].to_h { |name| [name, mark.attributes[name].to_f] } }
    end
    place = ->(text, side, svg) { svg[%r{<text[^>]*>(?:<title>[^<]*</title>)?#{Regexp.escape(text)}<}][/ #{side}="([\d.]+)"/, 1].to_f }

    ranks = Inkplot.plot { |plot| plot.y_axis(reverse: true).then { plot.line([1, 2], [1, 3]) } }.to_svg
    expect(place.call("1", "y", ranks)).to be < place.call("3", "y", ranks)

    list = Inkplot.plot { |plot| plot.y_axis(reverse: true).then { plot.bar(%w[top end], [2, 1], horizontal: true) } }.to_svg
    expect(place.call("top", "y", list)).to be < place.call("end", "y", list)

    hanging = marks.call("bar-mark") { |plot| plot.y_axis(reverse: true).then { plot.bar(%w[a b], [2, -1]) } }
    expect(hanging[0]["y"]).to be_within(0.1).of(hanging[1]["y"] + hanging[1]["height"])

    bins = marks.call("histogram-mark") { |plot| plot.x_axis(reverse: true).then { plot.histogram([1, 1, 5], bins: 2) } }
    expect(bins.map { |bin| bin["width"] }).to all(be_positive)
    expect(bins[0]["x"]).to be > bins[1]["x"]

    values = Inkplot.plot { |plot| plot.x_axis(reverse: true).then { plot.bar(%w[a b], [21, -13], horizontal: true, show_values: true) } }.to_svg
    expect(place.call("21", "x", values)).to be < place.call("-13", "x", values)
    expect(values[%r{<text[^>]*>(?:<title>[^<]*</title>)?21<}]).to include('text-anchor="end"')
    expect(values[%r{<text[^>]*>(?:<title>[^<]*</title>)?-13<}]).to include('text-anchor="start"')
  end

  it "rejects charts that a second y axis cannot describe" do
    expect { Inkplot.plot { |plot| plot.line([1, 2], axis: :x2) } }.to raise_error(ArgumentError, /:y or :y2/)
    expect { Inkplot.plot { |plot| plot.bar({ "a" => 1 }, horizontal: true, axis: :y2) } }.to raise_error(ArgumentError, /horizontal/)
    expect { Inkplot.plot { |plot| plot.line([1, 2], axis: :y2) }.to_svg }.to raise_error(ArgumentError, /left y axis/)
    unused = Inkplot.plot do |plot|
      plot.y2_axis(label: "Rain")
      plot.line([1, 2])
    end
    expect { unused.to_svg }.to raise_error(ArgumentError, /y2_axis needs a mark with axis: :y2/)
    stacks = Inkplot.plot do |plot|
      plot.bar({ "a" => 1 }, stacked: true)
      plot.bar({ "a" => 90 }, stacked: true, axis: :y2)
    end
    expect { stacks.to_svg }.to raise_error(ArgumentError, /share one y axis/)
  end

  def error_paths(chart)
    REXML::XPath.match(REXML::Document.new(chart.to_svg), "//*[@class='error-bar']").map { |path| path.attributes["d"].scan(/[\d.]+/).map(&:to_f).each_slice(2).to_a }
  end

  # The y values of both ends of each error bar, without its caps.
  def error_spans(chart)
    error_paths(chart).map { |points| points.map(&:last).minmax }.reject { |low, high| low == high }
  end

  def tick_labels(chart, anchor, size: anchor == "end" ? 11 : 10)
    REXML::XPath.match(REXML::Document.new(chart.to_svg), "/svg/text[@text-anchor='#{anchor}'][@font-size='#{size}']").map(&:text)
  end

  def mark_sizes(chart, css_class, dimension)
    REXML::XPath.match(REXML::Document.new(chart.to_svg), "//*[@class='#{css_class}']").map { |mark| mark.attributes[dimension].to_f }
  end

  it "draws notes and a legend next to stacked areas" do
    chart = described_class.plot(width: 400, height: 300) do |plot|
      2.times { |index| plot.area([1, 2, 3], [1, 2, 4], label: "part #{index}", stacked: true) }
      plot.vline(2)
      plot.vspan(1..2)
      plot.hspan(3..5)
      plot.legend(position: :top)
    end
    document = REXML::Document.new(chart.to_svg)
    points = lambda { |name|
      REXML::XPath.match(document, "//*[@class='#{name}']/@d").map { |path| path.value.scan(/-?[\d.]+/).map(&:to_f).each_slice(2).to_a }
    }
    axis = points.call("axis-line").first

    expect(points.call("rule-line").first.map(&:last)).to match_array(axis.map(&:last).minmax)
    expect(points.call("span").first.map(&:last).minmax).to eq(axis.map(&:last).minmax)
    expect(points.call("span").last.map(&:first).minmax).to eq(axis.map(&:first).minmax)
  end

  it "keeps stacked areas of negative values on a logarithmic axis" do
    chart = described_class.plot(width: 200, height: 150) do |plot|
      plot.y_axis(scale: :log)
      plot.area([1, 2, 3], [-5, 10, 100], stacked: true)
    end

    expect { chart.to_image }.to output(/ignores zero and negative values/).to_stderr
  end

  it "explains a histogram next to bars and shows NaN as the name of a bar" do
    expect do
      described_class.plot do |plot|
        plot.histogram([1, 2, 2])
        plot.bar(%w[a], [1])
      end.to_svg
    end.to raise_error(ArgumentError, "a histogram cannot share a chart with bars or boxes")
    expect(described_class.bar([1, Float::NAN], [2, 3]).to_svg).to include(">NaN<")
  end

  describe ".pie" do
    it "gives each slice its share of the circle and names it" do
      chart = Inkplot.pie({ "Ruby" => 3, "C" => 1, "none" => 0, "unknown" => nil }, title: "Code")
      document = REXML::Document.new(chart.to_svg)
      slices = REXML::XPath.match(document, "//*[@class='pie-slice']")

      expect(REXML::XPath.match(document, "//text").map(&:text)).to eq(["Code", "Ruby (75%)", "C (25%)", "none (0%)"])
      expect(slices.map { |slice| slice.elements["title"].text }).to eq(["Ruby: 3 (75%)", "C: 1 (25%)"])
      image = chart.to_image
      counts = %w[#0072B2 #E69F00].map { |color| image.bytes.unpack("N*").count(Tessel::Color.pack(color).unpack1("N")) }
      expect(counts[0].fdiv(counts[1])).to be_within(0.05).of(3)
      center_x = 238
      center_y = 191
      expect([[40, -40], [40, 40], [-40, 40]].map { |x, y| image[center_x + x, center_y + y] }).to eq([[0, 114, 178, 255]] * 3)
      expect(image[center_x - 40, center_y - 40]).to eq([230, 159, 0, 255])
    end

    it "leaves a hole, reads records, and fits into a grid" do
      records = [{ "name" => "a", "count" => "2" }, { "name" => "b", "count" => 2 }]
      ring = Inkplot.pie(records, x: "name", y: :count, hole: 0.5, theme: :dark, width: 300, height: 200)
      center = REXML::XPath.first(REXML::Document.new(ring.to_svg), "//*[@class='pie-gap']/@d").value.scan(/[\d.]+/).first(2).map(&:to_f)

      expect(ring.to_image[center[0].round, center[1].round + 20]).to eq([0x17, 0x1B, 0x22, 255])
      expect(REXML::XPath.match(REXML::Document.new(Inkplot.grid([ring, Inkplot.pie({ a: 1 })]).to_svg), "//*[@class='pie-slice']").length).to eq(3)
    end

    it "does not hide thin slices behind the gaps" do
      image = Inkplot.pie({ a: 1000, b: 3, c: 1000 }).to_image

      expect(image.bytes.unpack("N*").count(0xE69F00FF)).to be > (12 * 12) + 20
    end

    it "draws slices that are too thin to see in a pie" do
      svg = Inkplot.pie(%w[much little], [1e12, 1e-9]).to_svg

      expect(svg.scan("pie-slice").length).to eq(2)
      expect(svg).not_to include("NaN")
    end

    it "explains values that a pie cannot show" do
      expect { Inkplot.pie({ a: 2, b: -1 }) }.to raise_error(ArgumentError, "a pie cannot show negative values")
      [{}, { a: 0 }, { a: nil }].each { |data| expect { Inkplot.pie(data) }.to raise_error(ArgumentError, "a pie needs a positive value") }
      [1, -0.1, "0.5"].each { |hole| expect { Inkplot.pie({ a: 1 }, hole:) }.to raise_error(ArgumentError, /hole must be/) }
      expect { Inkplot.pie([1] * 8).to_svg(width: 300, height: 120) }.to raise_error(ArgumentError, /too small/)
    end
  end

  describe ".grid with shared axes" do
    let(:ticks) { ->(chart) { REXML::XPath.match(REXML::Document.new(chart.to_svg), "//text()").map(&:value).map(&:strip).reject(&:empty?) } }

    it "gives all charts the same ranges and categories" do
      charts = [Inkplot.bar({ "a" => 1, "b" => 2 }), Inkplot.bar({ "b" => 80, "c" => 90 })]
      expect(ticks.call(Inkplot.grid(charts)).tally).to include("a" => 1, "b" => 2, "100" => 1)
      expect(ticks.call(Inkplot.grid(charts, shared: true)).tally).to include("a" => 2, "b" => 2, "c" => 2, "100" => 2)
      expect(charts.first.to_svg).to eq(Inkplot.bar({ "a" => 1, "b" => 2 }).to_svg)

      sideways = [{ a: 1 }, { b: 90 }].map { |values| Inkplot.bar(values, horizontal: true) }
      expect(ticks.call(Inkplot.grid(sideways, shared: true)).tally).to include("a" => 2, "b" => 2, "100" => 2)
      [[charts.first, sideways.first], [charts.first, Inkplot.pie({ a: 1 })]].each do |mixed|
        expect { Inkplot.grid(mixed, shared: true) }.to raise_error(ArgumentError, "shared axes need charts with marks, all upright or all horizontal")
      end
    end

    it "keeps the labels of a time axis apart" do
      months = (1..12).map { |month| format("2026-%02d", month) }
      chart = Inkplot.plot(width: 300, height: 240) do |plot|
        plot.x_axis(type: :time)
        plot.line(months, months.each_index.to_a)
      end
      expect(chart.to_svg).to match(/rotate\(-?45/)
    end
  end

  describe ".grid" do
    let(:charts) do
      [Inkplot.line([1, 3, 2], title: "First"),
       Inkplot.bar({ "a" => 1, "b" => 2 }, width: 300, height: 200),
       Inkplot.line([5, 4], y_label: "ms", width: 400, height: 240)]
    end

    def positions(document)
      REXML::XPath.match(document, "//*[@class='chart']").map { |group| group.attributes["transform"].scan(/[\d.]+/).map(&:to_i) }
    end

    it "places charts in rows below the title" do
      grid = Inkplot.grid(charts, columns: 2, title: "Weekly <report>")
      document = REXML::Document.new(grid.to_svg)

      expect([grid.width, grid.height]).to eq([940, 36 + 360 + 240])
      expect(positions(document)).to eq([[0, 0], [0, 36], [640, 36], [0, 396]])
      expect(REXML::XPath.match(document, "//*[local-name()='text']").map(&:text)).to include("Weekly <report>", "First")
    end

    it "fills the requested size" do
      document = REXML::Document.new(Inkplot.grid(charts, columns: 3).to_svg(width: 601, height: 180))

      expect(document.root.attributes["viewBox"]).to eq("0 0 601 180")
      expect(positions(document)).to eq([[0, 0], [287, 0], [421, 0]])
    end

    it "clips every chart to its own plot area" do
      document = REXML::Document.new(Inkplot.grid([*charts, charts.first]).to_svg)
      ids = REXML::XPath.match(document, "//*[local-name()='clipPath']").map { |path| path.attributes["id"] }
      used = REXML::XPath.match(document, "//*[@clip-path]").map { |group| group.attributes["clip-path"][/#(.+)\)/, 1] }

      expect(ids.uniq).to eq(ids)
      expect(used.uniq).to match_array(ids)
      expect(ids.length).to eq(3)
    end

    it "rejects anything but charts and a positive number of columns" do
      [[], charts.first, [charts.first, 1], [Inkplot.grid(charts)]].each do |value|
        expect { Inkplot.grid(value) }.to raise_error(ArgumentError, "grid needs an array of charts")
      end
      [0, 1.5, nil].each do |columns|
        expect { Inkplot.grid(charts, columns:) }.to raise_error(ArgumentError, "columns must be a positive Integer")
      end
    end
  end

  it "gives charts with other plot areas other clip ids, so that they can share an HTML page" do
    ids = [Inkplot.line([1, 2]), Inkplot.line([1, 2], title: "Title")].map { |chart| chart.to_svg[/clipPath id="([^"]+)"/, 1] }

    expect(ids.uniq.length).to eq(2)
  end

  it "draws long series with fewer points and keeps their peaks" do
    values = Array.new(100_000) { |index| Math.sin(index / 5000.0) }
    values[43_210] = 9
    values[77_777] = -9
    x = (0...values.length).to_a
    numbers = ->(chart, name) { chart.to_svg[/<path class="#{name}" d="([^"]*)"/, 1].scan(/[\d.]+ [\d.]+/).map { |pair| pair.split.map(&:to_f) } }

    line = numbers.call(Inkplot.line(x, values), "mark-line")
    every = numbers.call(Inkplot.plot { |plot| plot.line(x, values, dash: true) }, "mark-line")
    expect(every.length).to eq(values.length)
    expect(line.length).to be < 12_000
    expect([line.first, line.last, line.minmax_by(&:last)]).to eq([every.first, every.last, every.minmax_by(&:last)])
    expect(line - every).to be_empty
    expect(numbers.call(Inkplot.area(x, values), "mark-area").length).to be < 12_000

    short = Array.new(500) { |index| index % 7 }
    expect(numbers.call(Inkplot.line(short), "mark-line").length).to eq(500)
  end
end
