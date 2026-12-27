<h1 align="center">Inkplot</h1>

<p align="center">Build clear SVG and PNG charts from plain Ruby data.</p>

<p align="center">
  <a href="https://github.com/rbgfx/inkplot/actions/workflows/main.yml"><img src="https://github.com/rbgfx/inkplot/actions/workflows/main.yml/badge.svg" alt="CI"></a>
  <a href="https://www.ruby-lang.org/"><img src="https://img.shields.io/badge/ruby-%3E%3D3.2-CC342D?logo=ruby&amp;logoColor=white" alt="Ruby 3.2+"></a>
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-MIT-750014.svg" alt="MIT license"></a>
</p>

Inkplot draws line, scatter, bar, area, histogram, step, box plot, and heatmap charts without runtime dependencies. SVG output uses only Ruby's standard library; optional PNG output needs `tessel` and `glyphic`.

## Install

Install the gem:

```sh
gem install inkplot
```

## Quick start

```ruby
require "inkplot"

chart = Inkplot.line([3, 1, 4, 1, 5, 9], title: "A small series")
chart.save("series.svg")
```

Use the builder to combine series and configure axes:

```ruby
chart = Inkplot.plot(width: 720, height: 420, theme: :dark) do |plot|
  plot.title "Quarterly requests"
  plot.x_axis(label: "Quarter")
  plot.y_axis(label: "Requests", min: 0)
  plot.line(%w[Q1 Q2 Q3 Q4], [18, 23, 28, 36], label: "Current")
  plot.line(%w[Q1 Q2 Q3 Q4], [14, 19, 21, 30], label: "Previous", dash: true)
  plot.hline(25, label: "Target")
  plot.legend(position: :top_right)
end

svg = chart.to_svg
```

## Command

`inkplot` draws a CSV, TSV, JSON, or JSON Lines file, or a table of Markdown, `psql`, or MySQL:

```sh
inkplot line temperatures.csv -t "Temperature" -o temperatures.svg
inkplot bar sales.csv -x quarter -y revenue,costs --stacked -o sales.png
inkplot bar orders.csv -x city -y price --combine sum
inkplot bar orders.csv -x city -y price --combine sum --top 10 --horizontal
inkplot scatter measurements.csv -x weight -y height -c species
inkplot line benchmark.csv --log --log-x --points
curl -s https://example.com/data.json | inkplot histogram -y duration --bins 20
psql -c "select city, count(*) from orders group by city" | inkplot bar --sort
seq 1 100 | awk '{ print sin($1 / 10) }' | inkplot line
inkplot line temperatures.csv -o - | termvas view -
```

The types are `line`, `step`, `area`, `scatter`, `bar`, `box`, `histogram`, `heatmap`, and `pie`. The first column gives the positions or names, and all other columns with numbers give the values. A single column is drawn in the order of its rows. `-x` and `-y` choose other columns. Dates such as `2026-11-30` get a time axis, and `14,047,594`, `7.5%`, and `$1,200` are numbers. `--stacked` puts bars or areas on top of each other, and `--percent` draws their shares of the sum. `--sort` puts the largest bars or slices first, and `--top 10` also leaves out all but the ten largest. A pie shows the rest as `other`. `--average 7` draws a moving average, the mean of each value and the six before it. `--log` and `--log-x` make logarithmic axes, `--min` and `--max` set the ends of the axis for the values, and `--reverse` turns that axis around. PNG files need the gems in [PNG output](#png-output). `-o -` writes a PNG to the standard output, so [Termvas](https://github.com/rbgfx/termvas) can show the chart in the terminal. `inkplot --help` lists all options.

## Builder options

`points: true` in `line` and `step` puts a dot on each value. In SVG, the tooltip of a dot shows the value.

The legend is beside the plot with `position: :top_right`, the default, or `:bottom_right`. It is drawn over the plot with `:top_left`, `:top`, `:bottom_left`, or `:bottom`. Charts with one labeled series have no legend.

Pass `format:` to control tick labels. `:thousands` writes 1200000 as 1,200,000, `:compact` writes it as 1.2M, and `:percent` writes 0.42 as 42%. For other labels, pass a callable. It receives the tick value: a number, a `Time`, or a category.

```ruby
chart = Inkplot.plot do |plot|
  plot.y_axis(label: "Revenue", format: ->(value) { "$#{value.round}k" })
  plot.y2_axis(label: "Margin", format: :percent)
  plot.bar(%w[Q1 Q2 Q3], [420, 550, 610])
  plot.line(%w[Q1 Q2 Q3], [0.21, 0.24, 0.31], axis: :y2)
end
```

Pass `reverse: true` to turn an axis around, for example for ranks and depths, or to list horizontal bars from the top:

```ruby
chart = Inkplot.plot do |plot|
  plot.y_axis(reverse: true)
  plot.bar(%w[First Second Third], [30, 24, 11], horizontal: true)
end
```

## PNG output

PNG rendering is optional and uses the pure Ruby [Tessel](https://github.com/rbgfx/tessel) and [Glyphic](https://github.com/rbgfx/glyphic) gems:

```sh
gem install tessel glyphic
```

```ruby
chart = Inkplot.line([3, 1, 4, 1, 5, 9], title: "A small series")
chart.save("series.png", scale: 2)
png_bytes = chart.to_png
```

Set `Inkplot.config.font` to a TrueType font path for Unicode text, or with Glyphic 0.7.0 or newer to the name of an installed font, such as `"Hiragino Sans"`. With Glyphic 0.8.0 or newer, an array such as `["Hiragino Sans", "Apple Color Emoji"]` takes each character from the first font that has it. Without a font path, PNG output uses Glyphic's small bitmap font, which has the letters of European languages; SVG uses the viewer's system fonts. SVG text also asks the viewer for the fonts that you choose by name, and falls back to its system fonts.

## Tooltips in SVG

A browser shows the values of a bar, a scatter point, a dot on a line, a histogram bin, a box, or a heatmap cell while the pointer rests on it, and the label of a line or an area. Open the SVG file, or put the result of `to_svg` into an HTML page. Images in an `<img>` element have no tooltips.

## Data and output

Charts accept arrays, hashes, CSV tables, and records with string or symbol keys. Scales include linear, logarithmic, time (`Time` and `Date`), and ordered categories. Light and dark themes, grouped and stacked bars, annotations, and terminal sparklines are included.

```ruby
latencies = [12, 13, 15, 15, 18, 21, 26, 42]
Inkplot.histogram(latencies, bins: :auto, x_label: "ms").save("latencies.svg")
```

Pass two arrays, or name the columns of records with `x:` and `y:`:

```ruby
Inkplot.bar(%w[Ruby Go Rust], [42, 28, 34])
Inkplot.bar([{ lang: "Ruby", stars: 42 }, { lang: "Go", stars: 28 }], x: :lang, y: :stars)
```

### Grouped and stacked charts

Name a column of the records with `color:` to draw one series for each of its values, with a legend. `line`, `scatter`, `area`, and `bar` accept it. Add `stacked: true` to `bar` or `area` to show the parts of a total:

```ruby
requests = [
  { day: "Mon", service: "Web", count: 30 }, { day: "Mon", service: "API", count: 44 },
  { day: "Tue", service: "Web", count: 24 }, { day: "Tue", service: "API", count: 51 }
]
Inkplot.bar(requests, x: :day, y: :count, color: :service).save("grouped.svg")
Inkplot.area(requests, x: :day, y: :count, color: :service, stacked: true).save("stacked.svg")
```

In the builder, pass `stacked: true` to each `plot.bar` or `plot.area`. The first one is at the bottom. A stacked area without a value at some position counts as 0 there.

`stacked: :percent` draws the share of each part instead, so that all bars are equally long:

```ruby
Inkplot.bar(requests, x: :day, y: :count, color: :service, stacked: :percent, show_values: true).save("shares.svg")
```

### Values on bars

Add `show_values: true` to `bar` to write its value at the end of each bar, in the `format:` of the axis:

```ruby
chart = Inkplot.plot(title: "Revenue") do |plot|
  plot.y_axis(format: :thousands)
  plot.bar(%w[Q1 Q2 Q3 Q4], [420_000, 550_000, 610_000, 580_000], show_values: true)
end
chart.save("values.svg")
```

In stacked bars, each part shows its own value, and parts that are too small for the text show none. When the bars of a series are too narrow for one of its values, that series shows none.

### Scatter points

`size:` in `scatter` maps a number for each point, or a column of the records, to larger dots. `radius:` sets the smallest dot in pixels. The default is 4, and a smaller value keeps thousands of points apart:

```ruby
random = Random.new(1)
sizes = Array.new(3000) { random.rand * 100 }
times = sizes.map { |size| (size * 2) + (random.rand * 60) }
Inkplot.scatter(sizes, times, radius: 1.5, x_label: "KB", y_label: "ms").save("requests.svg")
```

Where points still cover each other, `opacity:` shows how many there are, because places with more points become darker:

```ruby
Inkplot.scatter(sizes, times, radius: 3, opacity: 0.2).save("density.svg")
```

`trend: true` draws the straight line that fits the points best, one for each color. Its tooltip shows R², which is 1 when all points are on the line. On logarithmic axes, the line fits the logarithms of the values:

```ruby
Inkplot.scatter(sizes, times, radius: 1.5, opacity: 0.4, trend: true).save("trend.svg")
```

### Error bars

`line`, `scatter`, and `bar` take `error:`, the distance from each value to the ends of its error bar. Pass one number for all points, or an array with a number, a `[below, above]` pair, or `nil` for each point. With records, name a column:

```ruby
runs = [
  { parser: "json", mbs: 410, sd: 14 },
  { parser: "oj", mbs: 905, sd: 60 }
]
Inkplot.bar(runs, x: :parser, y: :mbs, error: :sd, y_label: "MB/s").save("throughput.svg")
```

### Bands

`band` fills the space between two values at each position, such as the uncertainty around a line or the lowest and highest temperature of a day. It has the color of the mark after it, unless you pass `color:`. Pass three arrays, or records with the keys of the values:

```ruby
days = [
  { day: 1, low: 11.2, mean: 15.0, high: 19.8 },
  { day: 2, low: 12.9, mean: 17.1, high: 22.4 },
  { day: 3, low: 9.7, mean: 13.2, high: 16.0 }
]
Inkplot.plot(title: "Temperature") do |plot|
  plot.band(days, x: :day, low: :low, high: :high)
  plot.line(days, x: :day, y: :mean)
end.save("temperature.svg")
```

The band breaks where one of the values is missing.

### Box plots

`box` summarizes a list of values for each category. The box holds the middle half of the values with a line at the median. The whiskers end at the last value within 1.5 box heights, and values beyond them are drawn as dots:

```ruby
latency = {
  "GET /login" => [21, 24, 25, 28, 30, 31, 36, 64],
  "GET /search" => [48, 70, 95, 101, 118, 140, 171, 290]
}
Inkplot.box(latency, y_label: "ms").save("latency.svg")
```

Use `horizontal: true` for long category names, and call `plot.box` more than once with a `label:` to compare groups. `Inkplot.box` also accepts records with `x:` for the category and `y:` for the value.

### Pie charts

`Inkplot.pie` shows the shares of a whole, clockwise from the top. The list beside it names each slice with its percentage:

~~~ruby
Inkplot.pie({ "Ruby" => 42, "C" => 25, "Objective-C" => 9 }, title: "Lines of code").save("pie.svg")
Inkplot.pie(orders, x: :country, y: :total, hole: 0.6).save("ring.svg")
~~~

`hole:` turns the pie into a ring. It is the inner radius as a part of the outer one. A bar chart shows small differences better, so keep pies for a few shares that differ clearly.

### Heatmaps

`heatmap` colors one cell for each pair of categories. Pass a hash of rows, such as a confusion matrix. Cells show their values when the text fits, and a key beside the plot shows the range:

```ruby
answers = {
  "cat" => { "cat" => 50, "dog" => 7 },
  "dog" => { "cat" => 11, "dog" => 41 }
}
Inkplot.heatmap(answers, x_label: "Predicted", y_label: "Actual").save("confusion.svg")
```

With records, name the columns with `x:`, `y:`, and `value:`. Rows and columns appear in the order of the data unless an axis has an `order:`, as in this calendar:

```ruby
require "date"

commits = (Date.new(2026, 1, 1)..Date.new(2026, 6, 30)).map do |date|
  { week: date.cweek, day: date.strftime("%a"), count: date.yday % 9 }
end
chart = Inkplot.plot(width: 720, height: 200) do |plot|
  plot.y_axis(order: %w[Mon Tue Wed Thu Fri Sat Sun])
  plot.heatmap(commits, x: :week, y: :day, value: :count, color: "green")
end
```

`color:` sets the color of the highest value, and `format:` sets the text of the values, as for an axis. A missing value leaves its cell empty.

### Two y axes

Give a mark `axis: :y2` to measure it on a second axis on the right, for values with another unit. `y2_axis` takes the same options as `y_axis`:

```ruby
months = %w[Mar Apr May Jun Jul Aug]
chart = Inkplot.plot(title: "Tokyo climate") do |plot|
  plot.y_axis(label: "Temperature (°C)", min: 0)
  plot.y2_axis(label: "Rain (mm)", min: 0)
  plot.bar(months, [117, 124, 137, 167, 153, 168], label: "Rain", axis: :y2)
  plot.line(months, [9.1, 14.4, 18.8, 21.9, 25.6, 27.1], label: "Temperature")
end
chart.save("climate.svg")
```

Grid lines, `hline`, `hspan`, and `annotate` belong to the left axis, so at least one mark has to use it. Heatmaps and horizontal bars have no second axis.

### Dates and annotations

Points with `Date` or `Time` positions get a time axis. The dates in a CSV file are strings, which are drawn as categories, so configure the x axis with `type: :time`:

```ruby
require "csv"

sales = CSV.parse(<<~DATA, headers: true)
  date,revenue
  2026-11-02,1290000
  2026-11-05,1420000
  2026-11-16,1380000
DATA
chart = Inkplot.plot(title: "Revenue") do |plot|
  plot.x_axis(type: :time)
  plot.y_axis(format: :thousands)
  plot.line(sales, x: "date", y: "revenue")
end
chart.save("revenue.svg")
```

A string starts with the year, as in `2026-11-30`, `2026/11/30 14:05`, or `2026-11`. A time without a zone is in the zone of your computer.

`plot.annotate(x, y, "text")` places text at a data point, beside its dot if there is one; `hline` and `vline` can also carry labels.

`hspan` and `vspan` color a part of the plot behind the data, such as a target range or an outage. They take a range of values or of positions. A range with one end reaches to the edge of the plot:

```ruby
Inkplot.plot(title: "Response time") do |plot|
  plot.x_axis(type: :time)
  plot.line(%w[2026-11-02 2026-11-03 2026-11-04 2026-11-05], [120, 135, 410, 128])
  plot.vspan("2026-11-03".."2026-11-04", label: "outage")
  plot.hspan(300.., label: "too slow", color: "#D55E00")
end.save("outage.svg")
```

### Several charts in one image

`Inkplot.grid` arranges charts in rows, from left to right, for a report or a dashboard. The result has the methods of a chart, such as `save` and `to_svg`:

```ruby
signups = Inkplot.line([18, 25, 21, 36, 43], title: "Signups")
plans = Inkplot.bar({ "Free" => 82, "Team" => 31, "Pro" => 12 }, title: "Plans")
latency = Inkplot.histogram([12, 13, 15, 15, 18, 21, 26, 42], title: "Latency (ms)")
report = Inkplot.grid([signups, plans, latency], columns: 2, title: "Week 51")
report.save("report.png", scale: 2)
```

Each chart keeps its theme. A column is as wide as its widest chart, and a row as high as its highest one, so the charts line up. Pass `width:` and `height:` to `save` or `to_svg` to fit the whole grid into another size.

With `shared: true`, all charts of the grid have the same axes, so that their marks can be compared. Heatmaps then share their colors, too. The command does this for each value of a column with `--facet`:

```sh
inkplot line sales.csv -x month -y sales --color product --facet city -o cities.svg
```

The [gallery](examples/gallery/README.md) contains 27 runnable examples. Regenerate its SVG previews with:

```sh
ruby examples/gallery.rb
```

### Animated charts

[Flipbook](https://github.com/rbgfx/flipbook) turns charts into a GIF or APNG animation. Set the ends of both axes, so that they stay in place while the values change:

```ruby
require "flipbook"
require "inkplot"

random = Random.new(3)
prices = 120.times.each_with_object([100.0]) { |_, list| list << list.last + random.rand(-3.0..3.4) }

frames = (2..prices.length).step(4).map do |count|
  Inkplot.plot(title: "Price", width: 480, height: 270) do |plot|
    plot.x_axis(min: 0, max: prices.length)
    plot.y_axis(min: 80, max: 130)
    plot.line(prices.first(count))
  end.to_image
end
Flipbook.write("prices.gif", frames, fps: 12)
```

## API contracts

- `to_svg` returns a standalone SVG string; `save` writes `.svg` or `.png` files. `to_png` returns PNG bytes and `to_image` returns a `Tessel::Image`.
- Lines, areas, and bands with more points than the plot can show are drawn with fewer. The first, lowest, highest, and last point of each quarter of a pixel stay, so peaks stay visible. Dashed lines keep all points.
- Paired x/y arrays must have the same length. Non-finite y values break line segments by default; use `gaps: :connect` to bridge them.
- `hline` and `hspan` extend the y axis when their values are outside the data. Bar, box, and heatmap categories always use a band scale, and a heatmap cannot share its chart with other marks.
- Stacked marks share one y axis. Error bars cannot be combined with stacked bars, and error values must not be negative.
- Explicit axis limits must be ordered. Log scales omit non-positive values. Time axes reject mixed time zones while preserving local daylight-saving transitions.
- Invalid scales, colors, dimensions, and file extensions raise `ArgumentError`.
- Charts provide `_repr_svg_` for notebook frontends and `to_inlay` for [Inlay](https://github.com/rbgfx/inlay); neither is a runtime dependency.

## Development

```sh
bundle install
bundle exec rake verify
```

## License

MIT. See [LICENSE.txt](LICENSE.txt).
