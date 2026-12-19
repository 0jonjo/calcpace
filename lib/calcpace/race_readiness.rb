# frozen_string_literal: true

# Module for deciding whether a race prediction is worth showing
#
# A prediction from VO2max (FitnessPredictor) assumes the runner is trained for
# the distance: the share of VO2max held over four hours is that of someone
# who has run long. For a runner whose longest run is 8 km that is optimistic
# at the half and misleading at the marathon — and it is the same in every
# predictor, Garmin's included. So the prediction is graded by the longest run
# the runner has done recently (the caller picks the window):
#
# - :hidden — too far from the distance to predict it at all
# - :noted  — shown, with a note that it assumes the long runs are still to come
# - :ready  — shown as it is
#
# Races up to NO_LONG_RUN_NEEDED_KM need no long run and are always :ready.
module RaceReadiness
  # Longest run (km) from which each race is shown, and from which it is shown
  # without a note.
  #
  # Marathon: in the Hokkaido Marathon study (494 male finishers), monthly
  # training volume only predicted the marathon time in the subgroups whose
  # longest run reached 21 km (Yamaguchi et al., 2023, Eur J Appl Physiol). The marathon is shown from 18 km, a
  # little under that on purpose: a runner between training cycles often sits a
  # few km below their usual long run, and hiding their marathon would read as
  # an error. That value is ours. Without a note from 30 km, the peak long run
  # of common marathon plans.
  #
  # Half marathon and 10 miles are always shown; the note goes away at about
  # 70% of the distance, the same share 30 km is of the marathon.
  RACE_READINESS_KM = {
    'half_marathon' => { shown_from: 0.0, ready_from: 15.0 },
    '10mile' => { shown_from: 0.0, ready_from: 11.0 },
    'marathon' => { shown_from: 18.0, ready_from: 30.0 }
  }.freeze

  # Races up to this distance need no long run behind their prediction
  NO_LONG_RUN_NEEDED_KM = 10.0

  # Grades a race prediction by the runner's longest recent run
  #
  # @param race [String, Symbol, Numeric] a race name from
  #   PaceCalculator::RACE_DISTANCES, or a distance in km (number or numeric
  #   string). A distance is graded by the shortest rule race it does not exceed
  #   (15 km by the 10 miles rule, 30 km by the marathon's), with 0.2 km of slack
  #   so 21.1 and 42.2 read as the half and the marathon
  # @param longest_run [Numeric] the longest recent run, in distance_unit (0 when none)
  # @param distance_unit [Symbol] :km (default) or :mi
  # @return [Symbol] :ready, :noted or :hidden
  # @raise [ArgumentError] if the race is unknown or longer than the marathon (no
  #   rule for ultras), or if longest_run is negative or not a finite number
  # @raise [Calcpace::UnsupportedUnitError] if distance_unit is not :km or :mi
  #
  # @example
  #   calc.race_readiness('marathon', 12.0)      #=> :hidden
  #   calc.race_readiness('marathon', 21.1)      #=> :noted
  #   calc.race_readiness('half_marathon', 15.0) #=> :ready
  #   calc.race_readiness('10k', 0)              #=> :ready
  def race_readiness(race, longest_run, distance_unit: :km)
    race_km = readiness_race_km(race)
    longest_km = longest_run_km(longest_run, distance_unit)
    return :ready if race_km <= NO_LONG_RUN_NEEDED_KM

    thresholds = readiness_thresholds(race, race_km)
    return :hidden if longest_km < thresholds[:shown_from]

    longest_km < thresholds[:ready_from] ? :noted : :ready
  end

  private

  # Slack (km) when a distance is matched to the rule race it does not exceed
  RULE_SLACK_KM = 0.2
  private_constant :RULE_SLACK_KM

  def readiness_race_km(race)
    numeric = race.is_a?(Numeric) ? race.to_f : Float(race, exception: false)
    unless numeric
      return PaceCalculator::RACE_DISTANCES.fetch(normalize_race_key(race)) do
        raise ArgumentError,
              "Unknown race: #{race}. Available races: #{PaceCalculator::RACE_DISTANCES.keys.join(', ')}"
      end
    end
    return numeric if numeric.finite? && numeric.positive?

    raise ArgumentError, "Race distance must be a positive number (got #{race.inspect})"
  end

  # The rule of the shortest rule race the distance does not exceed
  def readiness_thresholds(race, race_km)
    rule = RACE_READINESS_KM.keys
                            .sort_by { |name| PaceCalculator::RACE_DISTANCES[name] }
                            .find { |name| race_km <= PaceCalculator::RACE_DISTANCES[name] + RULE_SLACK_KM }
    raise ArgumentError, "No readiness rule for #{race}: races up to the marathon only" unless rule

    RACE_READINESS_KM[rule]
  end

  def longest_run_km(longest_run, distance_unit)
    value = Float(longest_run, exception: false)
    raise ArgumentError, "Longest run must be a number (got #{longest_run.inspect})" unless value&.finite?
    raise ArgumentError, "Longest run cannot be negative (got #{value})" if value.negative?

    normalize_distance_km(value, distance_unit)
  end
end
