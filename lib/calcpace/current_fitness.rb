# frozen_string_literal: true

# Module for reading a runner's current fitness as one number
#
# Every run gives a VO2max estimate, but most runs are not all-out, and an
# average of them says how easy the training was rather than what the runner
# can do: every race predictor (Riegel, Daniels/VDOT, Cameron) starts from a
# maximal result, and none turns a perceived effort into a VO2max. So the
# number is read from the best evidence instead — a race, a run the runner or
# the heart rate says was hard, the best continuous stretch of a recording
# (BestEffort) — and the caller decides which runs are recent enough to count.
#
# The rule, in order:
#
# 1. Estimates outside FitnessPredictor::SUPPORTED_VO2MAX_RANGE are dropped.
# 2. Among the evidence that is not a race, the best two are taken. The best
#    stands alone when it is the only one, or when something confirms the
#    effort (a race-level heart rate, see #effort_confirmed_by_heart_rate?)
#    and it is no more than ALONE_MARGIN above the second. Otherwise their
#    mean is the number: one estimate far above the rest is more often a data
#    error (a GPS jump, a mistyped distance) than a breakthrough.
# 3. A race sets the number when it is at least as high. A race read lower than the
#    training around it — a trail, a hot day, a run paced for someone else —
#    does not pull the number down.
# 4. With no evidence at all, the best fallback estimate is returned as a
#    floor: a number the runner is at least worth, said as such.
module CurrentFitness
  # The number, the evidence it was read from (as hashes with symbol keys,
  # carrying whatever keys the caller sent) and whether it is only a floor.
  CurrentFitnessResult = Struct.new(:vo2max, :basis, :floor)

  # Average heart rate, as a share of the maximum (%HRmax, not heart-rate
  # reserve), from which a run is taken as a hard effort. The gem already reads
  # an average under 85% of max as sub-maximal (Vo2maxEstimator); 88% keeps a
  # margin above that line. The value is ours, not taken from a study.
  HEART_RATE_CONFIRMATION = 0.88

  # How far above the second-best estimate a confirmed best may stand alone.
  # Ours, set after measuring the rule on Calcpace's accounts: beyond this the
  # best was more often a data error than a better day.
  ALONE_MARGIN = 0.15

  # Float slack, so a best exactly ALONE_MARGIN above the second stands alone
  MARGIN_TOLERANCE = 1e-9
  private_constant :MARGIN_TOLERANCE

  # How many of the best estimates are averaged when none stands alone
  BEST_EVIDENCE = 2

  # Reads the current fitness from the best evidence
  #
  # @param evidence [Array<Hash>] one hash per run: :vo2max (a number or numeric string, required),
  #   :race (true for a race — only true counts, not 'true' or 1), :confirmed (true when something confirms a hard
  #   effort — a heart rate, the runner's own word), plus any key the caller
  #   wants back in the basis. String keys are accepted
  # @param fallback [Array<Hash>] estimates to fall back on when there is no
  #   evidence, read as a floor (same shape, only :vo2max is read)
  # @return [CurrentFitnessResult, nil] nil when there is nothing to read
  # @raise [ArgumentError] if an entry is not a hash with a numeric :vo2max
  #
  # @example
  #   calc.current_fitness([{ vo2max: 36.8 }, { vo2max: 33.0 }]).vo2max                   #=> 34.9
  #   calc.current_fitness([{ vo2max: 36.8, confirmed: true }, { vo2max: 33.0 }]).vo2max  #=> 36.8
  #   calc.current_fitness([{ vo2max: 20.0, race: true }, { vo2max: 30.0 }]).vo2max       #=> 30.0
  def current_fitness(evidence, fallback: [])
    reading = evidence_reading(plausible_evidence(evidence))
    return CurrentFitnessResult.new(reading[0], reading[1], false) if reading

    floor = plausible_evidence(fallback).max_by { |item| item[:vo2max] }
    floor && CurrentFitnessResult.new(floor[:vo2max].round(1), [floor], true)
  end

  # Whether a run's average heart rate confirms a hard effort
  #
  # @param hr_avg [Numeric, nil] the run's average heart rate (bpm)
  # @param hr_max [Numeric, nil] the runner's maximum heart rate (bpm) — the
  #   profile's, or the highest the runner has recorded
  # @return [Boolean] false when either number is missing
  # @raise [Calcpace::NonPositiveInputError] if a given heart rate is not positive
  #
  # @example
  #   calc.effort_confirmed_by_heart_rate?(168, 190) #=> true
  #   calc.effort_confirmed_by_heart_rate?(150, 190) #=> false
  def effort_confirmed_by_heart_rate?(hr_avg, hr_max)
    return false if hr_avg.nil? || hr_max.nil?

    check_positive(hr_avg.to_f, 'Average heart rate')
    check_positive(hr_max.to_f, 'Maximum heart rate')
    hr_avg.to_f >= hr_max.to_f * HEART_RATE_CONFIRMATION
  end

  private

  # [vo2max, basis] or nil
  def evidence_reading(pool)
    races, others = pool.partition { |item| item[:race] == true }
    from_others = others_reading(others)
    best_race = races.max_by { |item| item[:vo2max] }
    return from_others unless best_race
    return from_others if from_others && from_others[0] > best_race[:vo2max].round(1)

    [best_race[:vo2max].round(1), [best_race]]
  end

  def others_reading(others)
    return nil if others.empty?

    top = others.max_by(BEST_EVIDENCE) { |item| item[:vo2max] }
    return [top.first[:vo2max].round(1), [top.first]] if stands_alone?(top)

    [(top.sum { |item| item[:vo2max] } / top.size).round(1), top]
  end

  def stands_alone?(top)
    return true if top.size == 1

    top.first[:confirmed] == true && top.first[:vo2max] <= (top.last[:vo2max] * (1 + ALONE_MARGIN)) + MARGIN_TOLERANCE
  end

  def plausible_evidence(items)
    Array(items).map { |item| normalized_evidence(item) }
                .select { |item| FitnessPredictor::SUPPORTED_VO2MAX_RANGE.cover?(item[:vo2max]) }
  end

  def normalized_evidence(item)
    raise ArgumentError, "Each piece of evidence must be a Hash (got #{item.inspect})" unless item.is_a?(Hash)

    evidence = item.transform_keys { |key| key.respond_to?(:to_sym) ? key.to_sym : key }
    vo2max = Float(evidence[:vo2max], exception: false)
    raise ArgumentError, "Evidence needs a numeric :vo2max (got #{evidence[:vo2max].inspect})" unless vo2max

    evidence.merge(vo2max: vo2max)
  end
end
