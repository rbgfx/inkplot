# Changelog

## [0.11.0] - 2026-12-30

- Print errors of the command also with `RUBYOPT=-W0`, which turns warnings off.
- Draw the cells of a heatmap with many columns without gaps. With 300 columns almost half of each row was empty, and with more columns than pixels all of it. Bars take the exact width of their categories too.
- Draw lines in PNG files as in SVG files. Sharp corners had a notch at their base, and spikes that SVG cuts off.
- Draw points and round ends of lines in PNG files as circles. They were half a pixel too wide, and some had a stray pixel below them.
- Draw text in PNG files at its exact place, which makes most small text sharper. It was up to half a pixel too far to the right and too low.

## [0.10.0] - 2026-12-28

- Print the version with `inkplot -v`, and the help with `inkplot help`, as the other commands of rbgfx do.
- Take colors as `[red, green, blue]` from 0 to 255, also with an opacity, as Tessel, Gesso, and Retouch do.
- Draw a single column of numbers in the order of its rows in the `inkplot` command, for example `seq 1 10 | inkplot line`.
- Read JSON Lines, the tables of Markdown, `psql`, and MySQL, and amounts such as `$1,200` in the `inkplot` command.
- Draw files of more than 50 KB with YJIT on Ruby 3.3 or newer in the `inkplot` command. A PNG line chart of 10,000 rows takes about half the time.
- Use the fonts that `Inkplot.config.font` names in SVG files too. Only their widths were used.
- Warn about characters that the chosen font does not have in PNG files. The warning appeared only without a font.
- Take several fonts in `Inkplot.config.font` and with `--font`, for example to draw color emoji in PNG files. It needs Glyphic 0.8.0.
- Name the command that lists fonts for the missing characters in the warning about them. It needs Glyphic 0.8.0.
- Draw a moving average with `--average 7` in the `inkplot` command, which shows the trend of values that go up and down.
- Put the largest bars or slices first with `--sort` in the `inkplot` command, and draw only the largest with `--top 10`.
- Draw a stacked area with `:percent` whose only sum is zero, which failed with an error of Ruby.
- Explain that `--combine` cannot use a column for both names and values, which failed with an error of Ruby.
- Draw a chart for each value of a column with `--facet COLUMN`. All of them have the same axes and colors, as with `shared: true` in `Inkplot.grid`.
- Keep the labels of a time axis apart. They touched when the axis went on after the last label.
- Draw lines, spans, and texts next to stacked areas. `vline`, `hspan`, `vspan`, and some legends failed there with a `TypeError`.
- Explain that a histogram cannot share a chart with bars or boxes, and accept `NaN` as the name of a bar. Both failed with an error of Ruby.
- Write a PNG with stacked areas of negative values on a logarithmic axis.
- Draw a pie with a slice that is a trillion times smaller than the others. The SVG had `NaN` in place of numbers.
- Draw the shares of a sum with `stacked: :percent` in `bar` and `area`, or `--percent` in the command. All bars are then equally long.
- Write a PNG to the standard output with `inkplot … -o -`, for example for `| termvas view -`, which shows it in the terminal.
- Read `14,047,594` and `7.5%` as numbers in the `inkplot` command, tables with semicolons and decimal commas, and tables without a row of names.
- Put the names of the columns on the right axes with `--horizontal`. They were swapped.
- Add `--show-values`, `--points`, and `--trend` to the `inkplot` command.
- Add `--log`, `--log-x`, `--min`, and `--max` to the `inkplot` command, for logarithmic axes and the ends of the axis for the values.
- Draw the column that `inkplot histogram -x` names. It drew all other columns.
- Reject options of the `inkplot` command that a type of chart does not use, such as `--stacked` for a pie. They had no effect.
- Draw the sum, the mean, or the count of rows with the same name with `--combine` in the `inkplot` command. A bar chart showed only the highest of them, and now asks for the option.
- Warn when bars cover each other, because their name is in the data more than once.
- Separate the thousands of values from 10,000 in the charts of the `inkplot` command.
- Draw CSV files with many rows in about 20% less time in the `inkplot` command.
- Draw the letters of `config.font` in PNG files with smoother edges.
- Color a part of the plot behind the data with `hspan(40..60)` and `vspan(from..to)`, such as a target range, a weekend, or an outage.
- Turn an axis around with `reverse: true`, or `--reverse` in the `inkplot` command, for ranks, depths, and horizontal bars that start at the top.

## [0.9.0] - 2026-12-26

- Add the `inkplot` command, which draws CSV, TSV, and JSON files, as in `inkplot line temperatures.csv -o temperatures.svg`.
- Draw pie charts with `Inkplot.pie`, and rings with `hole: 0.6`.
- Put a dot on each value of a line or a step chart with `points: true`. In SVG, its tooltip shows the value.
- Write PNG files of scatter charts about 25% faster. With a Tessel newer than 0.6.0, area charts take a fifth of the time.
- Draw PNG files of line, step, and area charts faster. A chart of four lines with 200 points each takes about 40% less time, and 60% less with YJIT. The images are the same.
- Draw a legend within the plot, such as `position: :top`, on top of the marks. Bars and areas covered it.
- Name the characters that a PNG file shows as `?`. The warning also appeared for characters that the font has.
- Give accented letters in PNG files the width of other letters. `São` was as wide as if it had a Japanese character.
- Shorten names of axes that are longer than the chart. Both of their ends were cut off.
- Show the values of horizontal bars in charts with more rows.
- Name the valid values when an option has an unknown one.

## [0.8.0] - 2026-12-26

- Draw the straight line that fits the points of a scatter chart best with `trend: true`. Its tooltip shows R².

## [0.7.0] - 2026-12-25

- Write lines and areas with many points to much smaller files. The SVG file of a line with 200,000 points has 0.13 MB instead of 3.1 MB, and takes about 40% less time. The chart looks the same, because only points within the same quarter of a pixel are left out.

## [0.6.0] - 2026-12-25

- Show where thousands of points crowd with `scatter(..., opacity: 0.2)`, which draws them translucent.
- Write large numbers short with `format: :compact`, as in 1.2k, 3.4M, and 4B.
- Describe a chart in one line at a prompt, as in `#<Inkplot::Chart 640x400>`, without its data.

## [0.5.0] - 2026-12-25

- Add `plot.band`, which fills the space between a low and a high value at each position, such as the uncertainty around a line.
- Write the values on bars with `show_values: true`, in the format of the axis.
- Render PNG lines and areas faster when many points share a pixel column. A line through 50,000 random values takes about a seventh of the time. Such lines lose a few stray pixels at their edges, and lines with fewer points do not change.
- Show the values of SVG marks in a tooltip when a browser displays the chart. Files with thousands of scatter points become about 40% larger.
- Stack areas with `stacked: true` in `plot.area`, which ignored the option and drew the areas over each other.
- Add `Inkplot.area`, and draw one series for each value of a column with `color:` in `Inkplot.bar`, as in `Inkplot.line`.
- Accept a color name in `color:` when the data are records. `Inkplot.line` and `Inkplot.scatter` looked for a column with that name and ignored the color.
- Add a second y axis on the right with `y2_axis`, for marks with `axis: :y2`.
- Add `Inkplot.grid`, which arranges several charts in one SVG or PNG.
- Read the columns named with `x:` and `y:` in the marks of `Inkplot.plot`, as in `plot.line(records, x: :date, y: :revenue)`. The marks ignored the names and drew the first two columns.
- Place the text of `annotate` beside the dot at its position. The dot covered the first letter. Text that would leave the plot goes to the other side of its position, instead of being cut off.
- Accept all CSS color names, such as `"steelblue"` and `"tomato"`. Only 24 of them worked.
- Raise an error for an option that a mark or chart does not have, such as `lable:` or `radius:` for a line. Such options were ignored.
- Raise an error that lists the columns when the data have no column with the name in `x:`, `y:`, or `size:`. The chart was empty.
- Read dates and times from strings on an axis with `type: :time`, such as `2026-11-30`, `2026/11/30`, or `2026-11-30 14:05` from a CSV file. Such axes accepted only `Date` and `Time` objects.
- Add `format: :thousands` and `format: :percent`, which write axis labels and heatmap values such as `1,200,000` and `42%`.
- Show the date at midnight on a time axis that shows hours of several days. It repeated `00:00` and `12:00` without a day.
- Draw the last label of a time axis whole, which was cut off at the right edge of the image, and leave out a month or year that begins before the data, which was drawn beside the plot.
- Label a logarithmic axis whose values are close together, such as 30 to 48. It had no labels.
- Give each whole number its own bin in `Inkplot.histogram` when `bins: :auto` would choose bins narrower than 2. Some bins held two numbers and others one or none, so a histogram of dice rolls had peaks and holes that are not in the data.
- Give the clip path of an SVG chart an `id` that depends on its plot area. All charts used `plot-clip`, so a browser cut every chart in an HTML page to the plot area of the first one. Update SVG snapshots of your charts after you upgrade, also because of the tooltips.

## [0.4.0] - 2026-12-24

Most charts look different from 0.3.2 because of the layout fixes below. Update image and SVG snapshots of your charts after you upgrade.

- Render PNG charts several times faster, also lines that jump up and down over thousands of points.
- Draw a dot for a line, step, or area point that has no neighbor. It was invisible.
- Label the ends of numeric axes, which were drawn without a value.
- Label every category that fits when names are long. Labels are rotated instead of skipped, wide y-axis labels are no longer cut off, and names and titles that still do not fit end in an ellipsis.
- Place right-hand legends in the margin reserved for them instead of on top of the data.
- Add the legend position `:bottom`, which was drawn at the top right.
- Load without the `cgi` warning of Ruby 4.0 in verbose mode.
- Draw horizontal bars, which were written with a negative height, and separate grouped ones.
- Keep numeric axes numeric when a series contains `nil` or `NaN`. They were drawn as unordered categories, and bar charts raised an error.
- Draw bars and histograms on logarithmic value axes, and accept `Date` and `Time` bar categories.
- Draw scatter points of different sizes at the same position in PNG output.
- Keep SVG output well-formed when text contains control characters, and label very large ticks in scientific notation.
- Apply `color:` in `Inkplot.line` and `Inkplot.scatter` when the data is not a list of records.
- Extend the y axis so that `hline` values outside the data stay visible.
- Draw scatter points on the edge of the plot whole instead of cutting them in half.
- Accept two arrays, or records with `x:` and `y:`, in `Inkplot.bar`.
- Add `format:` to `x_axis` and `y_axis` for custom tick labels.
- Add `error:` to `line`, `scatter`, and `bar` for error bars.
- Add `radius:` to `scatter` for smaller dots in charts with many points.
- Add box plots with `Inkplot.box` and `plot.box`.
- Add heatmaps with `Inkplot.heatmap` and `plot.heatmap`, and `order:` for the categories of `y_axis`.

## [0.3.2] - 2026-09-26

- Keep histogram scales finite at extreme numeric values and distinguish very small chart values on axes.
- Report when chart dimensions cannot fit labels or a legend.

## [0.3.1] - 2026-09-25

- Make PNG rendering and the expanded chart features available in the installed gem.
- Fix installation of optional renderer dependencies from RubyGems.

## [0.3.0] - 2026-09-25

- Add PNG rendering, time scales, histograms, category labels, and text annotations.
- Expand the gallery to 20 charts and add chart-to-Inlay integration.

## [0.1.0] - 2026-09-25

Initial release
