# frozen_string_literal: true

require_relative '../test_helper'

# Tests for CurrentFitness — the one number a runner's fitness is read as
class TestCurrentFitness < CalcpaceTest
  def test_mean_of_the_two_best_when_nothing_confirms_the_best
    fitness = @calc.current_fitness([{ vo2max: 36.8 }, { vo2max: 33.0 }, { vo2max: 30.0 }])

    assert_in_delta 34.9, fitness.vo2max
    assert_equal([36.8, 33.0], fitness.basis.map { |item| item[:vo2max] })
    refute fitness.floor
  end

  def test_confirmed_best_stands_alone_close_to_the_second
    fitness = @calc.current_fitness([{ vo2max: 36.8, confirmed: true }, { vo2max: 33.0 }])

    assert_in_delta 36.8, fitness.vo2max
    assert_equal 1, fitness.basis.size
  end

  def test_confirmed_best_far_above_the_second_is_averaged
    fitness = @calc.current_fitness([{ vo2max: 52.0, confirmed: true }, { vo2max: 40.0 }])

    assert_in_delta 46.0, fitness.vo2max
  end

  def test_single_piece_of_evidence_stands_alone
    assert_in_delta 41.0, @calc.current_fitness([{ vo2max: 41.0 }]).vo2max
  end

  def test_race_above_the_rest_sets_the_number
    fitness = @calc.current_fitness([{ vo2max: 40.0, race: true }, { vo2max: 30.0 }])

    assert_in_delta 40.0, fitness.vo2max
    assert fitness.basis.first[:race]
  end

  def test_race_below_the_rest_does_not_pull_it_down
    fitness = @calc.current_fitness([{ vo2max: 20.0, race: true }, { vo2max: 30.0 }, { vo2max: 28.0 }])

    assert_in_delta 29.0, fitness.vo2max
  end

  def test_only_true_marks_a_race_or_a_confirmation
    assert_in_delta 55.0, @calc.current_fitness([{ vo2max: 60.0, race: 0 }, { vo2max: 50.0 }, { vo2max: 49.0 }]).vo2max
    assert_in_delta 45.0, @calc.current_fitness([{ 'vo2max' => '50', 'confirmed' => 'false' }, { vo2max: 40.0 }]).vo2max
  end

  def test_a_number_standing_alone_is_rounded_like_a_mean
    assert_in_delta 36.8, @calc.current_fitness([{ vo2max: 36.8333 }]).vo2max, 1e-9
  end

  def test_race_equal_to_the_rest_is_the_basis
    fitness = @calc.current_fitness([{ vo2max: 30.0, race: true }, { vo2max: 30.0 }])

    assert fitness.basis.first[:race]
  end

  def test_best_exactly_fifteen_percent_above_stands_alone
    assert_in_delta 50.6, @calc.current_fitness([{ vo2max: 50.6, confirmed: true }, { vo2max: 44.0 }]).vo2max
  end

  def test_floor_is_rounded
    assert_in_delta 36.8, @calc.current_fitness([], fallback: [{ vo2max: 36.84567 }]).vo2max, 1e-9
  end

  def test_race_and_training_are_compared_as_shown
    fitness = @calc.current_fitness([{ vo2max: 36.87, race: true }, { vo2max: 36.85 }])

    assert fitness.basis.first[:race]
  end

  def test_keys_that_are_not_names_are_kept
    assert_in_delta 40.0, @calc.current_fitness([{ 1 => 2, vo2max: 40.0 }]).vo2max
  end

  def test_extra_keys_and_string_keys_travel_with_the_basis
    fitness = @calc.current_fitness([{ 'vo2max' => 40.0, 'id' => 7 }])

    assert_equal 7, fitness.basis.first[:id]
  end

  def test_implausible_estimates_are_ignored
    assert_in_delta 35.0, @calc.current_fitness([{ vo2max: 150.0 }, { vo2max: 35.0 }]).vo2max
  end

  def test_fallback_is_a_floor_when_there_is_no_evidence
    fitness = @calc.current_fitness([], fallback: [{ vo2max: 17.5 }, { vo2max: 14.9 }])

    assert_in_delta 17.5, fitness.vo2max
    assert fitness.floor
  end

  def test_evidence_wins_over_fallback
    refute @calc.current_fitness([{ vo2max: 30.0 }], fallback: [{ vo2max: 40.0 }]).floor
  end

  def test_nothing_gives_nil
    assert_nil @calc.current_fitness([])
  end

  def test_malformed_evidence_raises
    assert_raises(ArgumentError) { @calc.current_fitness([35.0]) }
    assert_raises(ArgumentError) { @calc.current_fitness([{ vo2max: 'fast' }]) }
  end

  def test_heart_rate_confirms_at_88_percent_of_max
    assert @calc.effort_confirmed_by_heart_rate?(168, 190)
    refute @calc.effort_confirmed_by_heart_rate?(167, 190)
  end

  def test_heart_rate_without_both_numbers_confirms_nothing
    refute @calc.effort_confirmed_by_heart_rate?(nil, 190)
    refute @calc.effort_confirmed_by_heart_rate?(160, nil)
  end

  def test_heart_rate_must_be_positive
    assert_raises(Calcpace::NonPositiveInputError) { @calc.effort_confirmed_by_heart_rate?(160, 0) }
  end
end
