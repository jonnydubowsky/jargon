# frozen_string_literal: true

# Saves every insight on a trail in one background run.
class SaveTrailInsightsJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  def perform(trail, only: nil, skip: nil)
    summary = trail.save_insights(only:, skip:)

    Rails.logger.info("SaveTrailInsightsJob trail #{trail.id}: #{summary.notice}")
  end
end
