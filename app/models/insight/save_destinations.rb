# frozen_string_literal: true

class Insight
  # Registry of save destinations (docs/INSIGHT_SAVE_SPEC.md). One Save fans
  # out through here: every configured destination fires by default, and
  # `only:`/`skip:` narrow the set per save. New destinations are additive —
  # a class responding to .key, .label, .configured?, and #save (returning a
  # Result with #status and #detail), registered in DESTINATIONS.
  #
  # Order matters: TurtleFile projects the note VaultNote writes, GitCommit
  # commits both files, and WebhookPost sends the note, so vault comes first
  # and Turtle comes before git.
  module SaveDestinations
    DESTINATIONS = [
      VaultNote,
      TurtleFile,
      InfranodusNote,
      GitCommit,
      WebhookPost
    ].freeze

    module_function

    def all = DESTINATIONS

    def configured = DESTINATIONS.select(&:configured?)

    def run(insight, only: nil, skip: nil)
      selected = DESTINATIONS.select { |destination| selected?(destination, only:, skip:) }
      results = selected.to_h { |destination| [destination.key, run_one(destination, insight)] }

      SaveResult.new(results)
    end

    def selected?(destination, only:, skip:)
      skipped = Array(skip).map(&:to_sym)
      return false if skipped.include?(destination.key)

      keys = Array(only).map(&:to_sym)
      keys.present? ? keys.include?(destination.key) : destination.configured?
    end

    # Last-resort isolation: destinations rescue their own expected errors;
    # anything unexpected still cannot take down the other destinations.
    def run_one(destination, insight)
      destination.new(insight).save
    rescue StandardError => e
      Rails.logger.error("[Insight::SaveDestinations] #{destination.key} failed unexpectedly: #{e.class}: #{e.message}")
      destination.error_result("#{destination.label} save failed unexpectedly.")
    end
  end
end
