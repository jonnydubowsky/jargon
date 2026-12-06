# frozen_string_literal: true

# A trail is one research session: the ordered sequence of questions asked and
# pages opened — the associative path from one idea to the next (Bush's memex
# trails). Pages and insights land in the global library as usual; the trail is
# the temporal layer on top.
class Trail < ApplicationRecord
  SaveSummary = Data.define(:total, :saved, :failed) do
    def notice
      failed.zero? ? "Saved #{saved} of #{total} insights." : "Saved #{saved} of #{total} insights; #{failed} had a failing destination."
    end
  end

  has_many :trail_steps, -> { order(:position) }, dependent: :destroy, inverse_of: :trail

  def display_name
    name.presence || "Untitled trail"
  end

  def record_search!(query)
    return if latest_step&.searched? && latest_step.query == query

    append_step!(action: :searched, query:).tap { autoname!(query) }
  end

  def record_opened!(article)
    return if latest_step&.opened? && latest_step.subject == article

    append_step!(action: :opened, subject: article)
  end

  def record_explored!(search)
    return if latest_step&.explored? && latest_step.subject == search

    append_step!(action: :explored, subject: search)
  end

  def latest_step
    trail_steps.last
  end

  # The complete insights of every article opened on the trail. An insight
  # that was merged into a parent is represented by that parent.
  def insights
    articles = trail_steps.opened.includes(:subject).filter_map(&:subject).grep(Article)
    article_ids = articles.map(&:id) + Article.where(parent_id: articles.map(&:id)).pluck(:id)

    root_ids = Insight.complete.roots.where(article_id: article_ids).pluck(:id)
    parent_ids = Insight.complete.children.where(article_id: article_ids).pluck(:parent_id)

    Insight.complete.where(id: (root_ids + parent_ids).uniq)
  end

  # Saves every insight on the trail through the destination registry
  # (docs/INSIGHT_SAVE_SPEC.md, "Bulk save"). Insights are saved and scored
  # one at a time, so only one writing-checker run is ever in flight.
  def save_insights(only: nil, skip: nil)
    results = insights.order(:created_at).map { |insight| insight.save_to_account(only:, skip:, score: :now) }

    SaveSummary.new(
      total: results.size,
      saved: results.count { |result| !result.error? && !result.unconfigured? },
      failed: results.count(&:error?)
    )
  end

  def save_insights_later(only: nil, skip: nil)
    SaveTrailInsightsJob.perform_later(self, only: only&.map(&:to_s), skip: skip&.map(&:to_s))
  end

  def latest_opened_article
    trail_steps.opened.last&.subject
  end

  private

  def append_step!(attributes)
    trail_steps.create!(attributes.merge(position: next_position))
  end

  def next_position
    (trail_steps.maximum(:position) || 0) + 1
  end

  def autoname!(query)
    update!(name: query.truncate(80)) if name.blank?
  end
end
