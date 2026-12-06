# frozen_string_literal: true

# Scores a saved insight note with the Jev writing checker after the save has
# returned. The checker takes about three seconds, so it never runs inline.
class ScoreWritingJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  def perform(insight, commit: false)
    insight.score_writing(commit:)
  end
end
