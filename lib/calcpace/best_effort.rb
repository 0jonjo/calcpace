# frozen_string_literal: true

# Module for finding the hardest continuous stretch inside a recorded run
#
# A run's average pace is a poor witness of fitness. Most runs are not
# all-out: an easy jog, a session whose recoveries are walked, a run that
# stops at every corner all read slow on average, and a VO2max estimated from
# that average says how easy the day was, not what the runner can do. The
# Daniels & Gilbert formula behind #estimate_vo2max assumes one continuous
# effort, as hard as the runner could hold for its duration.
#
# What a recording does show is the best stretch the runner actually ran
# without walking. This module finds it: the fastest window of a set distance
# (5, 3 or 2 km by default) inside the time and distance series that lasts
# long enough for the formula to hold, has no walking in it and no GPS jump.
# The window worth the highest VO2max is the run's best effort.
#
# Format-agnostic by design: a time series in seconds and a cumulative
# distance series in metres, sample by sample — what a FIT, GPX or TCX record
# and a Strava stream all reduce to. Cadence is optional; a per-leg cadence
# (FIT, Strava) is recognised and doubled.
module BestEffort
  # The best stretch of a run: its distance in metres, its duration in seconds
  # (scaled to exactly that distance), the VO2max it is worth, and the indexes
  # of the samples it starts and ends at.
  BestEffortResult = Struct.new(:distance_m, :seconds, :vo2max, :start_index, :end_index)

  # Distances searched by default. At the same speed a longer stretch is worth
  # a higher VO2max (the formula expects pace to drop with duration), so the
  # longest clean stretch a run holds is the one that usually wins.
  DEFAULT_EFFORT_DISTANCES_M = [5000, 3000, 2000].freeze

  # Shortest stretch read as an effort. Daniels & Gilbert (1979) fitted their
  # curve on races from about 3.5 minutes up; six minutes keeps a margin, so a
  # dash to a traffic light is never mistaken for what the runner can hold.
  MIN_EFFORT_SECONDS = 360

  # Slower than this (about 8:46/km) is walking. It sits just under the speed
  # at which people switch from walking to running on level ground, about
  # 2.0 m/s (Hreljac, 1993, Med Sci Sports Exerc 25:1158–1162), so a slow jog
  # still counts as running.
  WALK_SPEED_MPS = 1.9

  # Fewer steps than this is walking. When a sample has a cadence it decides on
  # its own — the step count is exact where GPS speed is noisy. Brisk walking is
  # commonly put at about 100–130 steps a minute and running rarely goes under
  # 150; 140 sits between them. The value is ours, checked on Calcpace's own
  # recordings, not taken from a study.
  WALK_CADENCE_SPM = 140

  # Walking a stretch may hold before it stops being one effort: a street
  # crossed on foot is tolerated, a walked recovery is not. Ours, as above.
  MAX_WALK_SECONDS = 60

  # Faster than this over GLITCH_WINDOW_SECONDS is a GPS jump. It is a little
  # under the pace of the 5000 m world record (12:35.36, about 6.6 m/s): no
  # recreational runner holds it for ten seconds inside a long effort, and a
  # jump in the track covers it easily.
  GLITCH_SPEED_MPS = 6.5

  # Half the width of the window the walking speed is read over, centred on the
  # sample: wide enough that one noisy sample does not turn a run into a walk,
  # centred so a walk is counted from about when it starts to about when it
  # ends. The speed is distance over moving time, so a stop does not drag it
  # into walking.
  SPEED_HALF_WINDOW_SECONDS = 10

  # How far back the speed behind the GPS-jump test is read. Short, so a jump
  # is not averaged away by the running around it.
  GLITCH_WINDOW_SECONDS = 10

  # Below this, sample to sample, the runner is standing, not walking: a pause
  # at a light. The time still counts against the stretch, which is penalty enough.
  STOPPED_SPEED_MPS = 0.3

  # Distance gained between two samples with the same timestamp beyond this is
  # a GPS jump: nothing covers ground in no time, and a few metres is rounding.
  ZERO_TIME_JUMP_M = 10

  # FIT files and Strava count the steps of one foot: running reads 75–95. A
  # recording whose median cadence is under this, and whose median moving speed
  # is a running speed, holds per-leg values and is doubled. Walking sits at
  # 100–130 steps a minute counted on both feet, so it is never doubled by the
  # cadence alone, and a slow walk counted per leg is not doubled either, as its
  # speed is a walking one.
  PER_LEG_CADENCE_CEILING = 100

  # Finds the best continuous effort inside a recorded run
  #
  # @param time [Array<Numeric>] elapsed seconds per sample, non-decreasing
  # @param distance [Array<Numeric>] cumulative metres per sample, non-decreasing,
  #   same length as time
  # @param cadence [Array<Numeric>, nil] steps per minute per sample (per-leg
  #   values are recognised and doubled); nil or zero samples are ignored
  # @param distances_m [Array<Numeric>] stretch lengths to search, in metres
  # @return [BestEffortResult, nil] the stretch worth the highest VO2max, or nil
  #   when the run holds no clean stretch of any of the distances
  # @raise [Calcpace::Error] if the series differ in length, hold an entry that is
  #   not a finite real number, or go backwards
  # @raise [Calcpace::NonPositiveInputError] if a searched distance is not positive
  # @raise [ArgumentError] if a searched distance is not a number
  #
  # @example A steady 5 km at 4:10/km
  #   time = (0..1300).to_a
  #   distance = time.map { |s| s * 4.0 }
  #   calc.best_effort(time: time, distance: distance).distance_m #=> 5000
  def best_effort(time:, distance:, cadence: nil, distances_m: DEFAULT_EFFORT_DISTANCES_M)
    targets = Array(distances_m).map { |meters| positive_meters(meters) }
    series = effort_series(time, distance, cadence)
    return nil unless series

    targets.filter_map { |meters| effort_over(series, meters) }.max_by(&:vo2max)
  end

  # Fastest time over a distance inside a recorded run, walking included
  #
  # The time the runner has already shown they can cover the distance in: a
  # stretch with walking in it still happened, so only GPS jumps are refused.
  # FitnessPredictor#race_times_from_vo2max takes it as a known time.
  #
  # @param time [Array<Numeric>] elapsed seconds per sample, non-decreasing
  # @param distance [Array<Numeric>] cumulative metres per sample, non-decreasing
  # @param distance_m [Numeric] distance in metres
  # @return [Float, nil] seconds, scaled to exactly distance_m, or nil when the
  #   run is shorter than the distance
  # @raise (see #best_effort)
  def best_time_for_distance(time:, distance:, distance_m:)
    meters = positive_meters(distance_m)
    series = effort_series(time, distance, nil)
    return nil unless series

    window = fastest_window(series, meters, min_seconds: 0, walking_allowed: true)
    window && window[2].round(1)
  end

  private

  def effort_over(series, meters)
    window = fastest_window(series, meters, min_seconds: MIN_EFFORT_SECONDS, walking_allowed: false)
    return nil unless window

    first, last, seconds = window
    BestEffortResult.new(meters.round, seconds.round(1), estimate_vo2max(meters / 1000.0, seconds), first, last)
  end

  # Two pointers over the cumulative distance: for each first sample, the
  # earliest last sample that closes the distance. Returns [first, last, seconds].
  def fastest_window(series, meters, min_seconds:, walking_allowed:)
    best = nil
    last = 0
    series.size.times do |first|
      last = series.closing_sample(first, last, meters)
      break unless last
      next unless series.usable?(first, last, min_seconds: min_seconds, walking_allowed: walking_allowed)

      seconds = series.seconds_over(first, last, meters)
      best = [first, last, seconds] if best.nil? || seconds < best[2]
    end
    best
  end

  def effort_series(time, distance, cadence)
    series = Series.new(Array(time), Array(distance), cadence)
    series.size < 2 ? nil : series
  end

  def positive_meters(meters)
    value = Float(meters, exception: false)
    raise ArgumentError, "Distance must be a number of metres (got #{meters.inspect})" unless value

    check_positive(value, 'Distance')
    value
  end

  # A recording read once for the window search: the samples, plus running
  # totals of walking seconds and GPS jumps, so any window is checked in
  # constant time. Running totals hold a leading zero, so what happened in the
  # samples after first, up to last, is total[last + 1] - total[first + 1].
  class Series
    attr_reader :time, :distance

    def initialize(time, distance, cadence)
      @time = time
      @distance = distance
      check!
      @moving = moving_seconds
      @moving_total = running_total(@moving)
      @walk_total = running_total(walk_seconds(steps_per_minute(cadence)))
      @glitch_total = running_total(glitch_flags)
    end

    def size = time.size

    # The earliest sample at or after last that closes meters from first, or nil
    def closing_sample(first, last, meters)
      last += 1 while last < size && distance[last] - distance[first] < meters
      last < size ? last : nil
    end

    def usable?(first, last, min_seconds:, walking_allowed:)
      return false if time[last] - time[first] < min_seconds
      return false if @glitch_total[last + 1] > @glitch_total[first + 1]

      walking_allowed || @walk_total[last + 1] - @walk_total[first + 1] <= MAX_WALK_SECONDS
    end

    # Window duration scaled to exactly meters
    def seconds_over(first, last, meters)
      (time[last] - time[first]) * meters / (distance[last] - distance[first])
    end

    private

    def check!
      raise Calcpace::Error, 'Time and distance series must have the same length' unless time.size == distance.size

      check_series(time, 'time')
      check_series(distance, 'distance')
    end

    def check_series(values, name)
      values.each do |value|
        next if value.is_a?(Numeric) && value.real? && value.finite?

        raise Calcpace::Error, "Every #{name} entry must be a finite number (got #{value.inspect})"
      end
      raise Calcpace::Error, "The #{name} series must be non-decreasing" if values.each_cons(2).any? { |a, b| b < a }
    end

    # Seconds the runner was moving in each sample (standing still is a pause)
    def moving_seconds
      time.each_index.map do |sample|
        next 0 if sample.zero?

        elapsed = time[sample] - time[sample - 1]
        moved = elapsed.positive? && (distance[sample] - distance[sample - 1]) >= STOPPED_SPEED_MPS * elapsed
        moved ? elapsed : 0
      end
    end

    # Seconds spent walking in each moving sample: its cadence says so, or,
    # without one, the moving speed around it does.
    def walk_seconds(steps)
      low = 0
      high = 0
      time.each_index.map do |sample|
        low += 1 while time[sample] - time[low] > SPEED_HALF_WINDOW_SECONDS
        high = window_end(sample, high)
        walking_sample?(sample, steps, low, high) ? @moving[sample] : 0
      end
    end

    # The last sample within SPEED_HALF_WINDOW_SECONDS after this one
    def window_end(sample, high)
      high += 1 while high + 1 < size && time[high + 1] - time[sample] <= SPEED_HALF_WINDOW_SECONDS
      high
    end

    def walking_sample?(sample, steps, low, high)
      return false if @moving[sample].zero?

      step_count = steps && steps[sample]
      return step_count < WALK_CADENCE_SPM if step_count&.positive?

      moving = @moving_total[high + 1] - @moving_total[low + 1]
      moving.positive? && (distance[high] - distance[low]) / moving.to_f < WALK_SPEED_MPS
    end

    # 1 for each sample that closes a GPS jump, 0 otherwise
    def glitch_flags
      from = 0
      time.each_index.map do |sample|
        next 0 if sample.zero?

        from = window_start(sample, from)
        jump?(from, sample) ? 1 : 0
      end
    end

    def jump?(from, to)
      elapsed = time[to] - time[from]
      gained = distance[to] - distance[from]
      elapsed.positive? ? gained / elapsed.to_f > GLITCH_SPEED_MPS : gained > ZERO_TIME_JUMP_M
    end

    # The earliest sample within GLITCH_WINDOW_SECONDS of this one — but always
    # at least the previous sample, so a sparse recording is read sample to sample.
    def window_start(sample, from)
      from += 1 while from < sample && time[sample] - time[from] > GLITCH_WINDOW_SECONDS
      [from, sample - 1].min
    end

    def steps_per_minute(cadence)
      return nil if cadence.nil?
      raise Calcpace::Error, 'Cadence series must have the same length as time' unless cadence.size == size

      values = cadence.map { |steps| steps.is_a?(Numeric) ? steps.to_f : 0.0 }
      per_leg?(values) ? values.map { |steps| steps * 2 } : values
    end

    # Per-leg when the median cadence is too low for steps on both feet and the
    # median moving speed is a running one
    def per_leg?(values)
      steps = median(values.select(&:positive?))
      steps && steps < PER_LEG_CADENCE_CEILING && median(moving_speeds).to_f >= WALK_SPEED_MPS
    end

    def moving_speeds
      time.each_index.reject { |sample| @moving[sample].zero? }
          .map { |sample| (distance[sample] - distance[sample - 1]) / @moving[sample].to_f }
    end

    def median(values) = values.empty? ? nil : values.sort[values.size / 2]

    def running_total(values)
      values.each_with_object([0]) { |value, totals| totals << (totals.last + value) }
    end
  end
  private_constant :Series
end
