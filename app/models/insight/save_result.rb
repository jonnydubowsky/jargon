# frozen_string_literal: true

class Insight
  # Aggregates the per-destination Results of one save fan-out. `results` is
  # an ordered hash of destination key => Result (each responds to #status
  # and #detail).
  class SaveResult
    QUIET_STATUSES = %i[skipped stub].freeze

    def initialize(results)
      @results = results
    end

    attr_reader :results

    def [](key)
      results[key.to_sym]
    end

    def notice
      results.values.filter_map { |result| result.detail.presence }.join(" ")
    end

    # Nothing ran or everything declined to write: tell the user how to
    # configure a destination rather than reporting failure.
    def unconfigured?
      results.empty? || results.values.all? { |result| QUIET_STATUSES.include?(result.status) }
    end

    def error?
      results.values.any? { |result| result.status == :error }
    end

    def vault_written?
      self[:vault]&.status == :written
    end

    # True when this save put the note under version control, so a later
    # change to the note (a recorded writing score) should be committed too.
    def git_recorded?
      %i[committed unchanged].include?(self[:git]&.status)
    end

    def all_failed?
      results.present? && results.values.all? { |result| result.status == :error }
    end
  end
end
