# frozen_string_literal: true

require_relative '../test_helper'

# Tests for RaceReadiness — whether a race prediction is worth showing
class TestRaceReadiness < CalcpaceTest
  def test_marathon_is_hidden_below_18_km
    assert_equal :hidden, @calc.race_readiness('marathon', 17.9)
  end

  def test_marathon_is_noted_from_18_to_30_km
    assert_equal :noted, @calc.race_readiness('marathon', 18.0)
    assert_equal :noted, @calc.race_readiness(:marathon, 29.9)
  end

  def test_marathon_is_ready_from_30_km
    assert_equal :ready, @calc.race_readiness('marathon', 30.0)
  end

  def test_half_marathon_is_never_hidden
    assert_equal :noted, @calc.race_readiness('half_marathon', 0)
    assert_equal :ready, @calc.race_readiness('half_marathon', 15.0)
  end

  def test_ten_miles
    assert_equal :noted, @calc.race_readiness('10mile', 10.9)
    assert_equal :ready, @calc.race_readiness('10mile', 11.0)
  end

  def test_short_races_need_no_long_run
    %w[1mile 5k 5mile 10k].each { |race| assert_equal :ready, @calc.race_readiness(race, 0) }
  end

  def test_longest_run_in_miles
    assert_equal :ready, @calc.race_readiness('marathon', 18.7, distance_unit: :mi)
  end

  def test_ultra_has_no_rule
    assert_raises(ArgumentError) { @calc.race_readiness('100k', 50) }
  end

  def test_unknown_race_raises
    assert_raises(ArgumentError) { @calc.race_readiness('ironman', 50) }
  end

  def test_non_finite_longest_run_raises
    assert_raises(ArgumentError) { @calc.race_readiness('marathon', Float::NAN) }
  end

  def test_race_given_as_a_distance
    assert_equal :noted, @calc.race_readiness(21.0975, 12)
    assert_equal :hidden, @calc.race_readiness(42.195, 12)
    assert_equal :ready, @calc.race_readiness(5, 0)
  end

  def test_any_distance_is_graded_by_the_next_rule_race
    assert_equal :ready, @calc.race_readiness(8, 0)
    assert_equal :noted, @calc.race_readiness(15, 5)
    assert_equal :noted, @calc.race_readiness('21.1', 12)
    assert_equal :hidden, @calc.race_readiness(42.2, 12)
    assert_equal :ready, @calc.race_readiness('10', 0)
  end

  def test_distance_beyond_the_marathon_raises
    assert_raises(ArgumentError) { @calc.race_readiness(50, 40) }
  end

  def test_negative_longest_run_raises
    assert_raises(ArgumentError) { @calc.race_readiness('marathon', -1) }
  end
end
