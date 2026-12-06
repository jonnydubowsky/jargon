# frozen_string_literal: true

class Insight
  # A writing score and the scorer that produced it. The two travel together:
  # a score means nothing without knowing which checker, at which version,
  # gave it (docs/INSIGHT_SAVE_SPEC.md, "Writing score").
  WritingScore = Data.define(:value, :source) do
    def initialize(value:, source:)
      raise ArgumentError, "writing score must be between 0 and 1" unless value.is_a?(Numeric) && value.between?(0, 1)
      raise ArgumentError, "writing score needs a source" if source.blank?

      super
    end
  end
end
