# frozen_string_literal: true

# Module for predicting race performances from a VO2max value
#
# This is the inverse of Vo2maxEstimator#estimate_vo2max: instead of asking
# "what fitness does this race result imply?", it asks "what race result does
# this fitness imply?".
#
# The Daniels & Gilbert (1979) model cannot be inverted in closed form — the
# %VO2max term mixes two exponentials of time with a quadratic in velocity —
# so the finish time is found by bisection on the time axis. VO2max decreases
# monotonically with time for a fixed distance, which makes the search exact
# to within the tolerance and guarantees the round trip:
#
#   estimate_vo2max(distance, predict_time_from_vo2max(vo2max, distance)) == vo2max
#
# Predicted times reproduce Daniels' published VDOT table within a few seconds
# for the shorter races and about a minute for the marathon.
module FitnessPredictor
  # Range of VO2max values the model is meaningful for. Below it the effort is
  # slower than a walk, above it faster than any human has run — in both cases
  # the resulting "prediction" would be arithmetic, not physiology.
  SUPPORTED_VO2MAX_RANGE = (10.0..100.0)

  # Bisection bounds, as seconds per kilometre: from 1:00/km (well beyond world
  # record pace) to 20:00/km (slower than walking). They bracket every VO2max
  # in SUPPORTED_VO2MAX_RANGE at any distance.
  FASTEST_PACE_SECONDS_PER_KM = 60.0
  SLOWEST_PACE_SECONDS_PER_KM = 1200.0

  # Search stops when the bracket is tighter than this many seconds or when the
  # VO2max at the midpoint is this close to the target
  TIME_TOLERANCE_SECONDS = 0.001
  VO2MAX_TOLERANCE = 1e-6

  # Races reported by #race_times_from_vo2max when none are given
  DEFAULT_RACES = %w[5k 10k half_marathon marathon].freeze

  # Predicts the finish time a given VO2max is worth over a given race
  #
  # @param vo2max [Numeric] VO2max in ml/kg/min (must be within SUPPORTED_VO2MAX_RANGE)
  # @param race [Numeric, String, Symbol] race distance in kilometres (or in
  #   miles via distance_unit: :mi), either numeric or as a numeric string
  #   ('10', '21.0975'), or a standard race name ('5k', '10k', 'half_marathon',
  #   'marathon', '1mile', '5mile', '10mile', '100k' — see
  #   PaceCalculator::RACE_DISTANCES)
  # @param distance_unit [Symbol, nil] unit of a numeric race distance — :km
  #   (default) or :mi. Rejected when race is a race name: standard races
  #   already carry their own distance
  # @return [Float] predicted finish time in seconds
  # @raise [Calcpace::NonPositiveInputError] if vo2max or distance are not positive
  # @raise [ArgumentError] if vo2max is outside the supported range, if a race
  #   name is not recognized, or if distance_unit is combined with a race name
  # @raise [Calcpace::UnsupportedUnitError] if distance_unit is not :km or :mi
  #
  # @note estimate_vo2max can report values below 10 for very slow efforts
  #   (walking pace); those estimates are outside this predictor's supported
  #   range on purpose — a race plan built on them would be meaningless
  #
  # @example
  #   calc.predict_time_from_vo2max(50, '5k')       #=> 1196.02 (≈19:56)
  #   calc.predict_time_from_vo2max(50, 'marathon') #=> 11439.74 (≈3:10:39)
  #   calc.predict_time_from_vo2max(50, 6.2, distance_unit: :mi)
  def predict_time_from_vo2max(vo2max, race, distance_unit: nil)
    target = validated_vo2max(vo2max)
    distance_km = predicted_race_distance_km(race, distance_unit)
    check_positive(distance_km, 'Distance')

    solve_time_for_vo2max(target, distance_km)
  end

  # Predicts the finish time and returns it as a clock time string
  #
  # @param (see #predict_time_from_vo2max)
  # @return [String] predicted finish time in HH:MM:SS format
  #
  # @example
  #   calc.predict_time_from_vo2max_clock(50, 'marathon') #=> '03:10:39'
  def predict_time_from_vo2max_clock(vo2max, race, distance_unit: nil)
    convert_to_clocktime(predict_time_from_vo2max(vo2max, race, distance_unit: distance_unit))
  end

  # Builds a full race-time table for one VO2max — one call per dashboard
  #
  # @param vo2max [Numeric] VO2max in ml/kg/min
  # @param races [Array<String, Symbol>, nil] race names to report
  #   (default: 5k, 10k, half marathon, marathon)
  # @param unit [Symbol] unit of the returned paces — :km (default) or :mi
  # @param known_times [Hash{String, Symbol => Numeric, String}, nil] times the
  #   runner has already run, race name => seconds or 'HH:MM:SS'. A prediction
  #   never comes out slower than a time already run over the same race: what
  #   the runner did is evidence the formula cannot overrule, and a prediction
  #   slower than it reads as an error. Pass only recent times (the caller picks
  #   the window), so an old best stops holding the prediction up on its own.
  #   Keys are matched to the races requested by distance ('5K', :'5k', '5k' and
  #   5 are one race); when one race is given twice the fastest time counts; a nil
  #   time is skipped; a key naming no requested race is ignored. A known time
  #   only holds up its own race: it does not move the others.
  #   With known_times, every entry also carries known_time_used: true when the
  #   known time replaced the prediction
  # @return [Hash{String => Hash}] race name => { time: seconds,
  #   time_clock: 'HH:MM:SS', pace: seconds per unit, pace_clock: 'HH:MM:SS' }
  # @raise [ArgumentError] if a race name is not recognized or vo2max is out of range
  # @raise [Calcpace::NonPositiveInputError] if vo2max is not positive
  # @raise [Calcpace::UnsupportedUnitError] if unit is not :km or :mi
  #
  # @example
  #   calc.race_times_from_vo2max(50)['10k']
  #   #=> { time: 2479.6, time_clock: '00:41:19', pace: 247.96, pace_clock: '00:04:07' }
  #   calc.race_times_from_vo2max(50, races: %w[5k 10mile], unit: :mi)
  #   calc.race_times_from_vo2max(36.8, races: %w[5k], known_times: { '5k' => 1500 })['5k'][:time] #=> 1500.0
  def race_times_from_vo2max(vo2max, races: nil, unit: :km, known_times: nil)
    meters = pace_unit_meters(unit)
    validated_vo2max(vo2max)
    known = normalized_known_times(known_times)

    Array(races || DEFAULT_RACES).to_h do |race|
      entry = race_time_entry(vo2max, race, meters, known && known[known_time_key(race)])
      [normalize_race_key(race), known ? entry : entry.except(:known_time_used)]
    end
  end

  private

  def race_time_entry(vo2max, race, meters, known_time)
    predicted = predict_time_from_vo2max(vo2max, race)
    seconds = known_time && known_time < predicted ? known_time : predicted
    pace = (seconds / (race_distance(race) * Converter::Distance::KM_TO_METERS / meters)).round(2)

    {
      time: seconds,
      time_clock: convert_to_clocktime(seconds),
      pace: pace,
      pace_clock: convert_to_clocktime(pace),
      known_time_used: seconds != predicted
    }
  end

  # race distance => fastest known seconds, or nil when no known times were given.
  # A known time is trusted as given: no check that it is humanly possible.
  # Races are matched by distance, so '5k', :'5K' and 5 are one race; a nil
  # time (no time over that distance yet) is skipped.
  def normalized_known_times(known_times)
    return nil if known_times.nil?
    raise ArgumentError, 'known_times must be a Hash of race => time' unless known_times.is_a?(Hash)

    known_times.each_with_object({}) do |(race, time), fastest|
      key = known_time_key(race) # an unknown race raises here
      next if time.nil? || time == false

      seconds = known_time_seconds(time)
      fastest[key] = [fastest[key], seconds].compact.min
    end
  end

  def known_time_key(race)
    race_distance(race).to_f.round(4)
  end

  def known_time_seconds(time)
    seconds = time.is_a?(Numeric) ? time.to_f : convert_to_seconds(time.to_s).to_f
    check_positive(seconds, 'Known time')
    seconds
  end

  # Same distance semantics as TrainingZones#training_paces_from_race: numeric
  # strings ('10') stay distances, only race names fall through to the lookup
  def predicted_race_distance_km(race, distance_unit)
    numeric = race.is_a?(Numeric) ? race : Float(race, exception: false)
    return normalize_distance_km(numeric, distance_unit || :km) if numeric

    reject_distance_unit_with_race_name!(distance_unit, race)
    race_distance(race)
  end

  def validated_vo2max(vo2max)
    value = vo2max.to_f
    check_positive(value, 'VO2max')
    return value if SUPPORTED_VO2MAX_RANGE.cover?(value)

    raise ArgumentError,
          "VO2max #{value} is outside the supported range " \
          "(#{SUPPORTED_VO2MAX_RANGE.min}–#{SUPPORTED_VO2MAX_RANGE.max} ml/kg/min)"
  end

  # Bisects the time axis for the finish time whose VO2max equals the target
  def solve_time_for_vo2max(target, distance_km)
    low = distance_km * FASTEST_PACE_SECONDS_PER_KM
    high = distance_km * SLOWEST_PACE_SECONDS_PER_KM
    ensure_vo2max_reachable!(target, distance_km, low, high)

    while high - low > TIME_TOLERANCE_SECONDS
      mid = (low + high) / 2.0
      value = raw_vo2max(distance_km, mid)
      return mid.round(2) if (value - target).abs < VO2MAX_TOLERANCE

      # VO2max falls as time grows: a midpoint fitter than the target means
      # the answer is a slower time (raise low), otherwise a faster one
      if value > target
        low = mid
      else
        high = mid
      end
    end

    ((low + high) / 2.0).round(2)
  end

  # Defensive bracket check: the search bounds cover the whole supported range
  # at every distance, so this only fires if those constants are ever widened
  def ensure_vo2max_reachable!(target, distance_km, low, high)
    reachable = raw_vo2max(distance_km, high)..raw_vo2max(distance_km, low)
    return if reachable.cover?(target)

    raise ArgumentError,
          "VO2max #{target} is not reachable over #{distance_km} km within the search bounds " \
          "(#{reachable.begin.round(1)}–#{reachable.end.round(1)} ml/kg/min)"
  end
end
