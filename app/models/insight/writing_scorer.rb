# frozen_string_literal: true

class Insight
  # The scorer that fills `writing_score` on a saved note.
  #
  # A scorer answers `score(text)` with an Insight::WritingScore, or nil when
  # it has no score to give. The score comes from the Jev writing checker (the
  # ModernBERT-base ranking-loss encoder in projects/shur/jev-writing), never
  # from a general model. Until that checker is wired in, the current scorer
  # is the stub, so every note's score stays empty.
  module WritingScorer
    def self.current
      Stub.new
    end
  end
end
