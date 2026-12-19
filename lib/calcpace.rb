# frozen_string_literal: true

require_relative 'calcpace/version'
require_relative 'calcpace/errors'
require_relative 'calcpace/calculator'
require_relative 'calcpace/cameron_predictor'
require_relative 'calcpace/age_grading'
require_relative 'calcpace/best_effort'
require_relative 'calcpace/environmental_adjuster'
require_relative 'calcpace/checker'
require_relative 'calcpace/converter'
require_relative 'calcpace/converter_chain'
require_relative 'calcpace/current_fitness'
require_relative 'calcpace/fitness_predictor'
require_relative 'calcpace/grade_adjusted_pace'
require_relative 'calcpace/lap_analyzer'
require_relative 'calcpace/pace_calculator'
require_relative 'calcpace/pace_converter'
require_relative 'calcpace/personalized_predictor'
require_relative 'calcpace/race_predictor'
require_relative 'calcpace/race_readiness'
require_relative 'calcpace/race_splits'
require_relative 'calcpace/stride_calculator'
require_relative 'calcpace/track_calculator'
require_relative 'calcpace/training_zones'
require_relative 'calcpace/vo2max_effort'
require_relative 'calcpace/vo2max_estimator'
require_relative 'calcpace/vo2max_norms'

# Calcpace - A Ruby gem for pace, distance, and time calculations
#
# Calcpace provides methods to calculate and convert values related to pace,
# distance, time, and speed. It supports various time formats and 42 different
# unit conversions.
#
# @example Basic velocity calculation
#   calc = Calcpace.new
#   calc.velocity(3600, 12000) #=> 3.333... (12000m in 3600s = 3.33 m/s)
#
# @example Time string calculations
#   calc = Calcpace.new
#   calc.checked_pace('01:00:00', 10) #=> 360.0 (1 hour / 10 km = 6:00/km pace)
#   calc.clock_pace('01:00:00', 10)   #=> '00:06:00'
#
# @example Unit conversions
#   calc = Calcpace.new
#   calc.convert(10, :km_to_mi)      #=> 6.21371 (10 km = 6.21 miles)
#   calc.convert(1, 'm_s_to_km_h')   #=> 3.6 (1 m/s = 3.6 km/h)
#
# @see https://github.com/0jonjo/calcpace
class Calcpace
  include AgeGrading
  include BestEffort
  include EnvironmentalAdjuster
  include Calculator
  include CameronPredictor
  include Checker
  include Converter
  include ConverterChain
  include CurrentFitness
  include FitnessPredictor
  include GradeAdjustedPace
  include LapAnalyzer
  include PaceCalculator
  include PaceConverter
  include PersonalizedPredictor
  include RacePredictor
  include RaceReadiness
  include RaceSplits
  include StrideCalculator
  include TrackCalculator
  include TrainingZones
  include Vo2maxEstimator
  include Vo2maxNorms

  # Creates a new Calcpace instance
  #
  # @return [Calcpace] a new instance ready to perform calculations
end
