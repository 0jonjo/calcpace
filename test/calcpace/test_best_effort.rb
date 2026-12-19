# frozen_string_literal: true

require_relative '../test_helper'

# Tests for BestEffort — the hardest continuous stretch inside a recorded run
class TestBestEffort < CalcpaceTest
  # One sample per second from segments of [seconds, metres per second, steps per minute]
  def series(*segments)
    time = [0]
    distance = [0.0]
    cadence = [segments.first[2]]
    segments.each do |seconds, speed, steps|
      seconds.times do
        time << (time.last + 1)
        distance << (distance.last + speed)
        cadence << steps
      end
    end
    { time: time, distance: distance, cadence: cadence }
  end

  def test_steady_run_is_its_own_best_effort
    effort = @calc.best_effort(**series([1300, 4.0, 170]))

    assert_equal 5000, effort.distance_m
    assert_in_delta 1250.0, effort.seconds, 0.1
    assert_equal @calc.estimate_vo2max(5.0, 1250.0), effort.vo2max
  end

  def test_walking_breaks_the_stretch
    run = series([720, 3.0, 165], [180, 1.3, 110], [720, 3.0, 165])
    effort = @calc.best_effort(**run)

    assert_equal 2000, effort.distance_m
    assert_in_delta 666.7, effort.seconds, 0.1
  end

  def test_a_minute_of_walking_is_tolerated
    run = series([700, 3.0, 165], [40, 1.3, 110], [700, 3.0, 165])

    assert_equal 3000, @calc.best_effort(**run, distances_m: [3000]).distance_m
  end

  def test_a_full_minute_of_walking_is_tolerated
    run = series([700, 3.0, 165], [60, 1.3, 110], [700, 3.0, 165])

    assert_equal 3000, @calc.best_effort(**run, distances_m: [3000]).distance_m
  end

  def test_more_than_a_minute_of_walking_breaks_the_stretch
    run = series([700, 3.0, 165], [70, 1.3, 110], [700, 3.0, 165])

    assert_nil @calc.best_effort(**run, distances_m: [3000])
  end

  def test_a_minute_of_walking_without_cadence_is_tolerated
    run = series([700, 3.0, 165], [60, 1.3, 165], [700, 3.0, 165]).except(:cadence)

    assert_equal 3000, @calc.best_effort(**run, distances_m: [3000]).distance_m
  end

  def test_a_long_walk_without_cadence_breaks_the_stretch
    run = series([700, 3.0, 165], [90, 1.3, 165], [700, 3.0, 165]).except(:cadence)

    assert_nil @calc.best_effort(**run, distances_m: [3000])
  end

  def test_stops_at_lights_are_not_walking
    run = series([400, 3.0, 165], [25, 0.0, 0], [300, 3.0, 165], [25, 0.0, 0], [400, 3.0, 165]).except(:cadence)
    effort = @calc.best_effort(**run, distances_m: [3000])

    assert_in_delta 1050.0, effort.seconds, 0.1
  end

  def test_gps_jump_at_a_repeated_timestamp_is_caught
    time = (0..70).map { |k| k * 15 } + (70..140).map { |k| k * 15 }
    distance = (0..70).map { |k| k * 45.0 } + (70..140).map { |k| 1500 + (k * 45.0) }
    effort = @calc.best_effort(time: time, distance: distance)

    assert_equal 3000, effort.distance_m
    assert_in_delta 1000.0, effort.seconds, 0.1
  end

  def test_best_time_refuses_distance_covered_in_no_time
    assert_nil @calc.best_time_for_distance(time: [0, 0, 1], distance: [0, 5000, 5003], distance_m: 5000)
  end

  def test_non_finite_entries_raise
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, 2], distance: [0.0, Float::NAN, 6.0]) }
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, Float::INFINITY], distance: [0.0, 3.0, 6.0]) }
  end

  def test_gps_jump_is_never_part_of_an_effort
    run = series([1500, 3.0, 165], [5, 50.0, 165], [600, 3.0, 165])
    effort = @calc.best_effort(**run)

    assert_equal 3000, effort.distance_m
    assert_operator effort.end_index, :<=, 1500
    assert_in_delta 1000.0, effort.seconds, 0.1
  end

  def test_high_per_leg_cadence_is_doubled
    time = (0..1300).to_a
    effort = @calc.best_effort(time: time, distance: time.map { |s| s * 4.0 }, cadence: time.map { 102 })

    assert_equal 5000, effort.distance_m
  end

  def test_walking_at_an_ordinary_cadence_is_not_doubled
    time = (0..4000).to_a

    assert_nil @calc.best_effort(time: time, distance: time.map { |s| s * 1.7 }, cadence: time.map { 105 })
  end

  def test_a_slow_walk_is_not_read_as_per_leg_running
    time = (0..4000).to_a

    assert_nil @calc.best_effort(time: time, distance: time.map { |s| s * 1.3 }, cadence: time.map { 90 })
  end

  def test_complex_entries_raise
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, Complex(2, 1)], distance: [0.0, 3.0, 6.0]) }
  end

  def test_per_leg_cadence_is_doubled
    run = series([1700, 3.0, 85])

    assert_equal 5000, @calc.best_effort(**run).distance_m
  end

  def test_cadence_is_optional
    run = series([1700, 3.0, 165]).except(:cadence)

    assert_equal 5000, @calc.best_effort(**run).distance_m
  end

  def test_low_cadence_is_walking_even_at_running_speed
    run = series([1300, 2.2, 120])

    assert_nil @calc.best_effort(**run)
  end

  def test_stretch_shorter_than_six_minutes_is_not_an_effort
    run = series([400, 3.0, 165])

    assert_nil @calc.best_effort(**run, distances_m: [1000])
  end

  def test_run_shorter_than_every_distance_has_no_effort
    assert_nil @calc.best_effort(**series([500, 3.0, 165]))
  end

  def test_fewer_than_two_samples_has_no_effort
    assert_nil @calc.best_effort(time: [0], distance: [0.0])
  end

  def test_mismatched_series_raise
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, 2], distance: [0.0, 3.0]) }
  end

  def test_non_numeric_entries_raise
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, nil, 2], distance: [0.0, 3.0, 6.0]) }
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, 2], distance: [0.0, nil, 6.0]) }
  end

  def test_backwards_series_raise
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 2, 1], distance: [0.0, 3.0, 6.0]) }
    assert_raises(Calcpace::Error) { @calc.best_effort(time: [0, 1, 2], distance: [0.0, 6.0, 3.0]) }
  end

  def test_non_positive_distance_raises
    assert_raises(Calcpace::NonPositiveInputError) { @calc.best_effort(**series([1300, 3.0, 165]), distances_m: [0]) }
  end

  def test_best_time_counts_walking
    run = series([900, 3.0, 165], [180, 1.3, 110], [900, 3.0, 165])

    assert_in_delta 1768.7, @calc.best_time_for_distance(**run.except(:cadence), distance_m: 5000), 1.0
  end

  def test_best_time_skips_gps_jumps
    run = series([1800, 3.0, 165], [5, 50.0, 165], [1800, 3.0, 165])

    assert_in_delta 1666.7, @calc.best_time_for_distance(**run.except(:cadence), distance_m: 5000), 0.1
  end

  def test_best_time_is_nil_when_the_run_is_shorter
    assert_nil @calc.best_time_for_distance(**series([500, 3.0, 165]).except(:cadence), distance_m: 5000)
  end
end
