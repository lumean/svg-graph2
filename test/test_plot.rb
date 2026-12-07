require 'test/unit'
require_relative '../lib/svggraph'
require_relative '../lib/SVG/Graph/DataPoint'

class TestSvgGraphPlot < Test::Unit::TestCase

  def setup
    DataPoint.reset_shape_criteria
    @output_folder = File.expand_path("percy.io_staticpages", __dir__)
  end

  def teardown
    DataPoint.reset_shape_criteria
  end

  def test_point_rows_keep_metadata_aligned_and_do_not_mutate_input
    points = [[3, 30, 'third', 'square', '/three'], [1, 10, 'first', nil, '/one']]
    graph = SVG::Graph::Plot.new(:add_popups => true)
    graph.add_data(:points => points, :title => 'Series')

    data = graph.instance_variable_get(:@data).first
    assert_equal([[1, 3], [10, 30]], data[:data])
    assert_equal(['first', 'third'], data[:description])
    assert_equal([nil, 'square'], data[:shape])
    assert_equal(['/one', '/three'], data[:url])
    assert_equal(3, points[0][0])
    assert_match(/first/, graph.burn)
  end

  def test_timeseries_accepts_point_rows_without_changing_subclass_data_layout
    graph = SVG::Graph::TimeSeries.new({})
    points = [['2020-01-02', 2, 'later'], ['2020-01-01', 1, 'earlier']]
    graph.add_data(:points => points, :title => 'Series')
    data = graph.instance_variable_get(:@data).first
    assert_equal([1, 2], data[:data][1])
    assert_equal(['earlier', 'later'], data[:description])
    assert_equal('2020-01-02', points[0][0])
    assert_match(/<svg/, graph.burn)
  end

  def test_point_rows_reject_ambiguous_or_incomplete_input
    graph = SVG::Graph::Plot.new({})
    assert_raise(ArgumentError) { graph.add_data(:points => [[1, 2]], :data => [1, 2]) }
    assert_raise(ArgumentError) { graph.add_data(:points => [[1, nil]]) }
    assert_raise(ArgumentError) { graph.add_data(:points => [[1, 2]], :shape => ['square']) }
  end

  def test_named_symbols_are_reused_and_other_shapes_keep_legacy_behavior
    DataPoint.configure_shape_criteria([/custom/, lambda { |x, y, line|
      ['circle', { 'cx' => x, 'cy' => y, 'r' => 7, 'class' => "dataPoint#{line}" }]
    }])
    graph = SVG::Graph::Plot.new(:point_symbols => {
      :square => :square,
      :star => ['path', { 'd' => 'M0 -3 L3 3 L-3 3 Z' }]
    })
    graph.add_data(:title => 'Series', :points => [[1, 1, nil, 'square'], [2, 2, nil, 'square'],
                                                   [3, 3, nil, 'star'], [4, 4, nil, 'custom']])
    svg = REXML::Document.new(graph.burn_svg_only)
    uses = REXML::XPath.match(svg, "//*[local-name()='use']")
    assert_equal(3, uses.length)
    assert_equal(uses[0].attributes['xlink:href'], uses[1].attributes['xlink:href'])
    assert_not_equal(uses[0].attributes['xlink:href'], uses[2].attributes['xlink:href'])
    assert_equal(2, REXML::XPath.match(svg, "//*[local-name()='defs']/*[local-name()='g']").length)
    assert_equal(1, REXML::XPath.match(svg, "//*[local-name()='circle' and @r='7']").length)
  end

  def test_line_charts_can_reuse_symbols
    graph = SVG::Graph::Line.new(:fields => ['a', 'b'], :point_symbols => { :diamond => :diamond })
    graph.add_data(:title => 'Series', :data => [1, 2], :shape => ['diamond', 'diamond'])
    svg = REXML::Document.new(graph.burn_svg_only)
    assert_equal(2, REXML::XPath.match(svg, "//*[local-name()='use']").length)
  end

  def test_strict_bounds_control_ticks_coordinates_and_clip_data
    graph = SVG::Graph::Plot.new(
      :key => false, :strict_bounds => true, :min_x_value => 1, :max_x_value => 9,
      :min_y_value => 1, :max_y_value => 9, :scale_x_divisions => 3,
      :scale_y_divisions => 3, :show_x_guidelines => true, :add_popups => true
    )
    graph.add_data(:data => [0, 0, 1, 1, 9, 9, 10, 10])
    root = REXML::Document.new(graph.burn_svg_only).root
    assert_equal([1, 4, 7], graph.send(:get_x_values))
    assert_equal([1, 4, 7], graph.send(:get_y_values))
    width = graph.instance_variable_get(:@graph_width)
    height = graph.instance_variable_get(:@graph_height)
    assert_in_delta(width, graph.send(:calc_coords, 8, 8)[:x], 0.0001)
    assert_in_delta(0, graph.send(:calc_coords, 8, 8)[:y], 0.0001)
    assert_in_delta(height, graph.send(:calc_coords, 0, 0)[:y], 0.0001)
    clip = REXML::XPath.first(root, "//*[local-name()='clipPath']")
    rect = clip.elements['rect']
    assert_in_delta(width, rect.attributes['width'].to_f, 0.0001)
    assert_in_delta(height, rect.attributes['height'].to_f, 0.0001)
    clipped = REXML::XPath.match(root, "//*[local-name()='g' and @clip-path]")
    assert_equal(2, clipped.length)
    line = REXML::XPath.first(clipped.first, ".//*[local-name()='path' and @class='line1']")
    assert_not_nil(line)
    ticks = REXML::XPath.match(root, "//*[local-name()='text' and @class='xAxisLabels']")
    assert_in_delta(width * 3 / 8.0, ticks[1].attributes['x'].to_f, 0.0001)
  end

  def test_regular_ticks_are_consistent_between_plot_and_timeseries
    plot = SVG::Graph::Plot.new(
      :key => false, :min_x_value => 0, :max_x_value => 10, :scale_x_divisions => 2
    )
    plot.add_data(:data => [0, 0, 10, 10])
    plot.burn
    assert_equal([0, 2, 4, 6, 8, 10], plot.send(:get_x_values))

    timeseries = SVG::Graph::TimeSeries.new(
      :key => false, :min_x_value => '2020-01-01', :max_x_value => '2020-01-05',
      :scale_x_divisions => 86_400
    )
    timeseries.add_data(:data => ['2020-01-01', 0, '2020-01-05', 10])
    timeseries.burn
    expected = (1..5).map { |day| Time.local(2020, 1, day).to_i }
    assert_equal(expected, timeseries.send(:get_x_values))
  end

  def test_no_css_inlines_styles_for_single_and_grouped_selectors
    graph = SVG::Graph::Plot.new(:key => false, :no_css => true)
    graph.add_data(:data => [1, 1, 2, 2])
    document = REXML::Document.new(graph.burn_svg_only)
    line = REXML::XPath.first(document, "//*[local-name()='path' and @class='line1']")
    point = REXML::XPath.first(document, "//*[local-name()='circle' and @class='dataPoint1']")

    assert_match(/stroke: #ff0000/, line.attributes['style'])
    assert_match(/fill: #ff0000/, point.attributes['style'])
  end

  def test_additional_style_sheet_is_appended_to_default_styles
    graph = SVG::Graph::Plot.new(
      :key => false, :additional_style_sheet => '.line1 { stroke: #123456; }'
    )
    graph.add_data(:data => [1, 1, 2, 2])
    document = REXML::Document.new(graph.burn_svg_only)
    style = REXML::XPath.first(document, "//*[local-name()='style']")
    css = style.children.find { |child| child.is_a?(REXML::CData) }.value

    assert_includes(css, '.graphBackground')
    assert_includes(css, '.line1 { stroke: #123456; }')
    assert_operator(
      css.index('.line1 { stroke: #123456; }'),
      :>,
      css.index('/* End copy for external style sheet */')
    )
  end

  def test_additional_style_sheet_is_inlined_with_no_css
    graph = SVG::Graph::Plot.new(
      :key => false, :no_css => true,
      :additional_style_sheet => '.line1 { stroke: #123456; }'
    )
    graph.add_data(:data => [1, 1, 2, 2])
    document = REXML::Document.new(graph.burn_svg_only)
    line = REXML::XPath.first(document, "//*[local-name()='path' and @class='line1']")
    point = REXML::XPath.first(document, "//*[local-name()='circle' and @class='dataPoint1']")

    assert_match(/stroke: #123456/, line.attributes['style'])
    assert_match(/fill: #ff0000/, point.attributes['style'])
  end

  def test_plot_subclass_can_format_x_axis_independently
    plot_class = Class.new(SVG::Graph::Plot) do
      def draw_x_labels
        previous_format = number_format
        self.number_format = '%d'
        super
      ensure
        self.number_format = previous_format
      end
    end
    graph = plot_class.new(
      :key => false, :number_format => '%.2f', :scale_x_integers => true,
      :scale_x_divisions => 1, :scale_y_divisions => 0.25,
      :min_x_value => 0, :max_x_value => 2, :min_y_value => 0, :max_y_value => 1
    )
    graph.add_data(:data => [0, 0.1, 2, 0.9])
    document = REXML::Document.new(graph.burn_svg_only)
    x_labels = REXML::XPath.match(document, "//*[local-name()='text' and @class='xAxisLabels']")
    y_labels = REXML::XPath.match(document, "//*[local-name()='text' and @class='yAxisLabels']")

    assert_equal(%w[0 1 2], x_labels.map(&:text))
    assert_includes(y_labels.map(&:text), '0.25')
    assert_equal('%.2f', graph.number_format)
  end

  def test_strict_integer_ticks_do_not_move_fractional_bounds
    graph = SVG::Graph::Plot.new(:key => false, :strict_bounds => true,
                                 :min_x_value => 1.5, :max_x_value => 4.5,
                                 :min_y_value => -1.5, :max_y_value => 1.5,
                                 :scale_x_integers => true, :scale_y_integers => true)
    graph.add_data(:data => [1, -2, 5, 2])
    graph.burn
    assert_equal(1.5, graph.send(:min_x_range))
    assert_equal([2, 3, 4], graph.send(:get_x_values))
    assert_equal([-1, 0, 1], graph.send(:get_y_values))
  end

  def test_strict_bounds_reject_invalid_range
    graph = SVG::Graph::Plot.new(:key => false, :strict_bounds => true,
                                 :min_x_value => 4, :max_x_value => 4)
    graph.add_data(:data => [1, 2, 5, 3])
    assert_raise(ArgumentError) { graph.burn }

    graph = SVG::Graph::Plot.new(:key => false, :strict_bounds => true, :scale_x_divisions => 0,
                                 :scale_x_integers => true)
    graph.add_data(:data => [1, 2, 5, 3])
    assert_raise(ArgumentError) { graph.burn }
  end

  def test_timeseries_strict_bounds_use_dates_and_clip_points
    graph = SVG::Graph::TimeSeries.new(:key => false, :strict_bounds => true,
                                       :min_x_value => '2020-01-02', :max_x_value => '2020-01-04',
                                       :min_y_value => 0, :max_y_value => 10,
                                       :timescale_divisions => '1 day')
    graph.add_data(:data => ['2020-01-01', 1, '2020-01-05', 9])
    root = REXML::Document.new(graph.burn_svg_only).root
    expected_ticks = (2..4).map { |day| Time.local(2020, 1, day).to_i }
    assert_equal(expected_ticks, graph.send(:get_x_values))
    assert_equal(Time.local(2020, 1, 2).to_i, graph.send(:min_x_range))
    assert_not_nil(REXML::XPath.first(root, "//*[local-name()='clipPath']"))
  end

  def test_plot

      projection = [
       6, 11,    0, 5,   18, 7,   1, 11,   13, 9,   1, 2,   19, 0,   3, 13,
       7, 9
      ]
      actual = [
       0, 18,    8, 15,    9, 4,   18, 14,   10, 2,   11, 6,  14, 12,
       15, 6,   4, 17,   2, 12
      ]

      graph = SVG::Graph::Plot.new({
        :height => 500,
        :width => 300,
        :key => false,
        :scale_x_integers => true,
        :scale_y_integers => true,
      })

      graph.add_data({
        :data => projection,
        :title => 'Projected',
      })

      graph.add_data({
        :data => actual,
        :title => 'Actual',
      })

      out=graph.burn()
      root = REXML::Document.new(out).root
      [projection, actual].each_with_index do |data, index|
        series = index + 1
        assert_equal(1, REXML::XPath.match(
          root, "//*[local-name()='path' and @class='line#{series}']"
        ).length)
        assert_equal(data.length / 2, REXML::XPath.match(
          root, "//*[local-name()='circle' and @class='dataPoint#{series}']"
        ).length)
      end
  end

  def test_plot_axis_range_expands_to_include_data_outside_configured_bounds
    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :max_x_value => 9,
      :max_y_value => 9,
      :min_x_value => 6,
      :min_y_value => 6,
      :scale_x_divisions => 3,
      :scale_y_divisions => 3
    })

    graph.add_data({
      :data => [5,5,  12,12,  6,6,  9,9,  7,7,  10,10],
      :title => '10',
    })

    out = graph.burn()
    File.write(File.expand_path("plot_#{__method__}.html", @output_folder), out)
    root = REXML::Document.new(out).root
    points = REXML::XPath.match(root, "//*[local-name()='circle' and @class='dataPoint1']")

    assert_equal(5, graph.send(:min_x_range))
    assert_equal(12, graph.send(:max_x_range))
    assert_equal(5, graph.send(:min_y_range))
    assert_equal(12, graph.send(:max_y_range))
    assert_equal(6, points.length)
  end

  def test_default_plot_emits_polyline_connecting_data_points
    actual = [
      0, 18,    8, 15,    9, 4,   18, 14,   10, 2,   11, 6,  14, 12,
      15, 6,   4, 17,   2, 12
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
    })
    out=graph.burn()
    assert_match(/path.*class='line1'/, out)
  end

  def test_disabling_show_lines_does_not_emit_polyline_connecting_data_points
    actual = [
      0, 18,    8, 15,    9, 4,   18, 14,   10, 2,   11, 6,  14, 12,
      15, 6,   4, 17,   2, 12
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :show_lines => false,
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
    })

    out=graph.burn()
    assert_no_match(/path class='line1' d='M.* L.*'/, out)
  end

  def test_popup_values_round_to_integer_by_default_in_popups
    actual = [
      0.1, 18,    8.55, 15.1234,    9.09876765, 4,
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :number_format => "%s"
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
    })

    out=graph.burn()
    File.write(File.expand_path("plot_#{__method__}.html", @output_folder), out)
    assert_no_match(/\(0.1, 18\)/, out)
    assert_match(/\(0, 18\)/, out)
    assert_no_match(/\(8.55, 15.1234\)/, out)
    assert_match(/\(9, 15\)/, out) # round up
    assert_no_match(/\(9.09876765, 4\)/, out)
    assert_match(/\(9, 4\)/, out)
  end

  def test_do_not_round_popup_values_shows_decimal_values_in_popups
    actual = [
      0.1, 18,    8.55, 15.1234,    9.09876765, 4,
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :round_popups => false,
      :number_format => "%s"
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
    })

    out=graph.burn()
    File.write(File.expand_path("plot_#{__method__}.html", @output_folder), out)
    assert_match(/\(0.1, 18\)/, out)
    assert_no_match(/\(0, 18\)/, out)
    assert_match(/\(8.55, 15.1234\)/, out)
    assert_no_match(/\(8, 15\)/, out)
    assert_match(/\(9.09876765, 4\)/, out)
    assert_no_match(/\(9, 4\)/, out)
  end

  def test_description_is_shown_in_popups_if_provided
    actual = [
      8.55, 15.1234,    9.09876765, 4,     0.1, 18,
    ]
    description = [
     'first',    'second',          'third',
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :round_popups => false,
      :number_format => "%s"
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
      :description => description,
    })

    out=graph.burn()
    File.write(File.expand_path("plot_#{__method__}.html", @output_folder), out)
    assert_match(/\(8.55, 15.1234, first\)/, out)
    assert_no_match(/\(8.55, 15.1234\)/, out)
    assert_match(/\(9.09876765, 4, second\)/, out)
    assert_no_match(/\(9.09876765, 4\)/, out)
    assert_match(/\(0.1, 18, third\)/, out)
    assert_no_match(/\(0.1, 18\)/, out)
  end

  def test_popups_render_after_all_data_point_labels
    graph = SVG::Graph::Plot.new(
      :key => false, :add_popups => true, :show_data_values => true
    )
    graph.add_data(:data => [1, 1, 2, 2, 3, 3], :title => 'Series')
    root = REXML::Document.new(graph.burn_svg_only).root
    popup_groups = REXML::XPath.match(root, "//*[local-name()='g' and @visibility='hidden']")
    labels = REXML::XPath.match(root, "//*[local-name()='text' and @class='dataPointLabel']")
    points = REXML::XPath.match(root, "//*[local-name()='circle' and @class='dataPoint1']")

    assert_equal(3, popup_groups.length)
    assert_equal(3, labels.length)
    assert_equal(3, points.length)
    popup_layer = popup_groups.first.parent
    foreground = popup_layer.parent

    assert_same(foreground, labels.first.parent)
    assert_same(popup_layer, foreground.elements.to_a.last)
    assert_equal([popup_layer], popup_groups.map(&:parent).uniq)
  end

  def test_combine_different_shapes_based_on_description
    actual = [
     8.55, 15.1234,         9.09876765, 4,                  2.1, 18,
    ]
    description = [
     'one is a circle',     'two is a rectangle',           'three is a rectangle with strikethrough',
    ]

    # multiple array of the form
    # [ regex ,
    #   lambda taking three arguments (x,y, line_number for css)
    #     -> return value of the lambda must be an array: [svg tag name,  Hash with keys "points" and "class"]
    # ]
    DataPoint.configure_shape_criteria(
      [/^t.*/, lambda{|x,y,line| ['polygon', {
          "points" => "#{x-1.5},#{y+2.5} #{x+1.5},#{y+2.5} #{x+1.5},#{y-2.5} #{x-1.5},#{y-2.5}",
          "class" => "dataPoint#{line}"
        }]
      }],
      [/^three.*/, lambda{|x,y,line| ['line', {
          "x1" => "#{x-4}",
          "y1" => y.to_s,
          "x2" => "#{x+4}",
          "y2" => y.to_s,
          "class" => "axis"
        }]
      },"OVERLAY"],
    )
    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :round_popups => false,
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
      :shape => description,
    })

    out=graph.burn()
    File.write(File.expand_path("plot_#{__method__}.html", @output_folder), out)
    assert_match(/polygon.*points/, out)
    assert_match(/line.*axis/, out)
  end

  def test_popup_radius_is_10_by_default
    actual = [
     1, 1,    5, 5,     10, 10,
    ]
    description = [
     'first',    'second',          'third',
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :round_popups => false,
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
      :description => description,
    })

    out=graph.burn()
    assert_match(/circle .*r='10'/, out)
    assert_match(/circle .*onmouseover=.*/, out)

  end

  def test_popup_radius_is_overridable
    actual = [
     1, 1,    5, 5,     10, 10,
    ]
    description = [
     'first',    'second',          'third',
    ]

    graph = SVG::Graph::Plot.new({
      :height => 500,
      :width => 300,
      :key => true,
      :scale_x_integers => true,
      :scale_y_integers => true,
      :add_popups => true,
      :round_popups => false,
      :popup_radius => 1.23
    })

    graph.add_data({
      :data => actual,
      :title => 'Actual',
      :description => description,
    })

    out=graph.burn()
    assert_match(/circle .*r='1.23'/, out)
    assert_match(/circle .*onmouseover=.*/, out)

  end
end
