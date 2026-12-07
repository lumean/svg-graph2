require_relative '../lib/svggraph'
require_relative '../lib/SVG/Graph/DataPoint'
require 'minitest/autorun'
require 'minitest/reporters'

reporter_options = { :color => true }
Minitest::Reporters.use! [Minitest::Reporters::DefaultReporter.new(reporter_options)]


class TestSvgGraph < Minitest::Test

  def test_side_by_side_bars_have_distinct_positions_within_each_field
    graph = SVG::Graph::Bar.new(
      :fields => %w(Jan Feb), :stack => :side, :bar_gap => false, :key => false
    )
    graph.add_data(:data => [2, 4], :title => 'First')
    graph.add_data(:data => [6, 8], :title => 'Second')

    root = REXML::Document.new(graph.burn_svg_only).root
    bars = REXML::XPath.match(root, "//*[local-name()='rect' and starts-with(@class, 'fill')]")

    assert_equal(4, bars.length)
    assert_equal(%w[fill1 fill2], bars.first(2).map { |bar| bar.attributes['class'] })
    assert_operator(bars[1].attributes['x'].to_f, :>, bars[0].attributes['x'].to_f)
    assert_operator(bars[3].attributes['x'].to_f, :>, bars[2].attributes['x'].to_f)
  end

  def test_horizontal_bars_extend_from_zero_in_the_correct_direction
    graph = SVG::Graph::BarHorizontal.new(
      :fields => %w(Loss Gain), :scale_divisions => 1, :key => false
    )
    graph.add_data(:data => [-5, 10], :title => 'Change')

    root = REXML::Document.new(graph.burn_svg_only).root
    bars = REXML::XPath.match(root, "//*[local-name()='rect' and starts-with(@class, 'fill')]")

    assert_equal(2, bars.length)
    assert_in_delta(0, bars[0].attributes['x'].to_f, 0.001)
    assert_operator(bars[0].attributes['width'].to_f, :>, 0)
    assert_operator(bars[1].attributes['x'].to_f, :>, bars[0].attributes['x'].to_f)
    assert_operator(bars[1].attributes['width'].to_f, :>, bars[0].attributes['width'].to_f)
  end

  def test_horizontal_bar_value_labels_accept_frozen_styles
    chart = Class.new(SVG::Graph::BarHorizontal) do
      def make_datapoint_text(x_position, y_position, value, style = '')
        super(x_position, y_position, value, style.freeze)
      end
    end
    graph = chart.new(
      :fields => %w[Small Large], :key => false,
      :show_data_values => true, :show_actual_values => true
    )
    graph.add_data(:data => [1, 100])
    root = REXML::Document.new(graph.burn_svg_only).root
    labels = REXML::XPath.match(root, "//*[local-name()='text' and @class='dataPointLabel']")

    assert_equal(2, labels.length)
    assert_includes(labels.last.attributes['style'], 'text-anchor: end;')
  end

  def test_line_chart_places_markers_in_field_order_and_connects_them
    graph = SVG::Graph::Line.new(:fields => %w(A B C), :key => false)
    graph.add_data(:data => [1, 4, 2], :title => 'Series')

    root = REXML::Document.new(graph.burn_svg_only).root
    line = REXML::XPath.first(root, "//*[local-name()='path' and @class='line1']")
    points = REXML::XPath.match(root, "//*[local-name()='circle' and @class='dataPoint1']")
    x_positions = points.map { |point| point.attributes['cx'].to_f }
    y_positions = points.map { |point| point.attributes['cy'].to_f }

    refute_nil(line)
    assert_equal(3, points.length)
    points.each do |point|
      coordinates = "#{point.attributes['cx']} #{point.attributes['cy']}"
      assert_includes(line.attributes['d'], coordinates)
    end
    assert_operator(x_positions[0], :<, x_positions[1])
    assert_operator(x_positions[1], :<, x_positions[2])
    assert_operator(y_positions[1], :<, y_positions[0])
    assert_operator(y_positions[2], :>, y_positions[1])
  end

  def test_schedule_bar_width_tracks_interval_duration
    graph = SVG::Graph::Schedule.new(:key => false, :timescale_divisions => '1 days')
    graph.add_data(
      :data => %w[Short 2020-01-01 2020-01-03 Long 2020-01-02 2020-01-05],
      :title => 'Tasks'
    )

    root = REXML::Document.new(graph.burn_svg_only).root
    bars = REXML::XPath.match(root, "//*[local-name()='rect' and starts-with(@class, 'fill')]")

    assert_equal(2, bars.length)
    assert_operator(bars[0].attributes['width'].to_f, :>, 0)
    assert_operator(bars[1].attributes['width'].to_f, :>, bars[0].attributes['width'].to_f)
    assert_operator(bars[1].attributes['y'].to_f, :<, bars[0].attributes['y'].to_f)
  end

  def test_error_bars_render_stems_and_caps_for_each_value
    graph = SVG::Graph::ErrBar.new(
      :fields => %w(Jan Feb), :errorBars => [1, 2], :key => false
    )
    graph.add_data(:data => [10, 20], :title => 'Sales')

    root = REXML::Document.new(graph.burn_svg_only).root
    error_lines = REXML::XPath.match(
      root, "//*[local-name()='line' and @style='stroke:rgb(0,0,0);stroke-width:1']"
    )
    stems, caps = error_lines.partition do |line|
      line.attributes['x1'] == line.attributes['x2']
    end

    assert_equal(2, stems.length)
    assert_equal(4, caps.length)
    stems.each { |line| refute_equal(line.attributes['y1'], line.attributes['y2']) }
    caps.each do |line|
      assert_equal(line.attributes['y1'], line.attributes['y2'])
      assert_operator(line.attributes['x2'].to_f, :>, line.attributes['x1'].to_f)
    end
  end

  def test_pie_100_percent
    fields = %w(Internet TV Newspaper Magazine Radio)
    data1 = [0, 3, 0, 0, 0]
    data2 = [0, 6, 0, 0, 0]

    graph = SVG::Graph::Pie.new(
      :height => 500,
      :width => 300,
      :fields => fields,
      :show_data_labels => true,
      :show_actual_values => true,
      :show_shadow => false,
      :key => false
    )
    graph.add_data(:data => data1, :title => 'data1')
    graph.add_data(:data => data2, :title => 'data2')
    out = graph.burn
    root = REXML::Document.new(out).root
    slices = REXML::XPath.match(root, "//*[local-name()='circle' and starts-with(@class, 'fill')]")
    labels = REXML::XPath.match(root, "//*[local-name()='text' and @class='dataPointLabel']")

    assert_equal(1, slices.length)
    assert_equal('fill2', slices.first.attributes['class'])
    assert_equal(['TV [9.0] 100%', 'TV [9.0] 100%'], labels.map { |label| label.text.strip })

  end # test_pie_100_percent

end

