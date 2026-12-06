# frozen_string_literal: true

class Insight
  # Writes the insight as a Markdown note carrying the ShurIQ `type: insight`
  # front-matter contract (docs/INSIGHT_SAVE_SPEC.md) into the user's vault.
  # When the vault folder is synced (Obsidian Sync, iCloud, or any durable
  # write) the file write IS the publish.
  #
  # Re-saves are idempotent: contract keys are refreshed and `modified` bumps,
  # while keys owned by other systems (`writing_score` and its source,
  # `dkr_relations`, `sbpi_dimensions`, or anything user-added) are preserved
  # from the existing file. The body is regenerated from the insight record,
  # which is the source of truth for content.
  #
  # Saving never scores the writing. #record_writing_score fills
  # `writing_score` and its source afterwards, from a background job.
  class VaultNote
    Result = Data.define(:status, :path, :detail) do
      def written? = status == :written
      def scored? = status == :scored
      def unscored? = status == :unscored
      def skipped? = status == :skipped
      def error? = status == :error
    end

    DEFAULT_FOLDER = "Insights"

    # Keys this destination owns and refreshes on every save, in canonical
    # front-matter order. Everything else in an existing note is preserved.
    OWNED_KEYS = %w[
      type title id created modified status origin tags style_guide reader
      source source_title evidence_label
    ].freeze

    VALID_STATUSES = %w[active archive reference].freeze

    class << self
      def key = :vault
      def label = "Vault"
      def configured? = vault_path.present?
      def vault_path = ENV["JARGON_VAULT_PATH"].presence

      def insights_folder
        raw = ENV.fetch("JARGON_VAULT_INSIGHTS_FOLDER", DEFAULT_FOLDER)
        raw.to_s.split(%r{[\\/]}).reject { |part| part.blank? || part == "." || part == ".." }.join(File::SEPARATOR)
      end

      def style_guide = ENV.fetch("JARGON_NOTE_STYLE_GUIDE", "house-voice-canon")
      def reader = ENV.fetch("JARGON_NOTE_READER", "Jonny")
      def evidence_label = ENV.fetch("JARGON_NOTE_EVIDENCE_LABEL", "REPORTED")

      def error_result(detail) = Result.new(status: :error, path: nil, detail:)
    end

    def initialize(insight, vault_path: self.class.vault_path, folder: self.class.insights_folder)
      @insight = insight
      @vault_path = vault_path
      @folder = folder
    end

    def save
      return skipped("Vault skipped (JARGON_VAULT_PATH not set).") if @vault_path.blank?

      path = destination
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, to_markdown(existing: read_existing(path)))

      Result.new(status: :written, path:, detail: "Saved markdown note to #{display_path(path)}.")
    rescue SystemCallError, ArgumentError, Psych::Exception => e
      Rails.logger.error("Insight::VaultNote failed for #{@insight.nanoid}: #{e.class}: #{e.message}")
      self.class.error_result("Vault save failed.")
    end

    # Scores the insight's own text with the Jev writing checker and stores
    # the score with its source in the saved note. When the checker gives no
    # score, both are stored empty, so a note never keeps a score for text it
    # no longer contains.
    def record_writing_score
      return skipped("Vault skipped (JARGON_VAULT_PATH not set).") if @vault_path.blank?

      path = destination
      return skipped("Writing score skipped (note not saved yet).") unless File.exist?(path)

      score = JevWritingScorer.call(body_markdown)
      recorded = { "writing_score" => score, "writing_score_source" => (JevWritingScorer::SOURCE if score) }
      existing = read_existing(path)
      File.write(path, to_markdown(existing: existing.merge(recorded))) unless existing.slice(*recorded.keys) == recorded

      Result.new(status: score ? :scored : :unscored, path:, detail: score ? "Writing score recorded." : "No writing score.")
    rescue SystemCallError, ArgumentError, Psych::Exception => e
      Rails.logger.error("Insight::VaultNote writing score failed for #{@insight.nanoid}: #{e.class}: #{e.message}")
      self.class.error_result("Writing score could not be saved.")
    end

    # The note as other destinations should send it: the saved file when
    # there is one, so keys other systems added travel with it, and a fresh
    # rendering otherwise.
    def markdown
      saved_path ? File.read(saved_path) : to_markdown
    end

    def front_matter
      contract_front_matter(saved_path ? read_existing(saved_path) : {})
    end

    # Where the note sits in the vault, or nil when it has not been saved.
    def saved_path
      return if @vault_path.blank?

      path = destination
      path if File.exist?(path)
    end

    def to_markdown(existing: {})
      fm = contract_front_matter(existing)
      body = [body_markdown, evidence_section].compact_blank.join("\n\n")

      <<~MARKDOWN
        ---
        #{yaml_front_matter(fm)}---

        #{body}
      MARKDOWN
    end

    private

    def skipped(detail)
      Result.new(status: :skipped, path: nil, detail:)
    end

    def destination
      root = File.expand_path(@vault_path)
      relative = File.join(*[@folder.presence, filename].compact)
      path = File.expand_path(relative, root)

      raise ArgumentError, "Vault note path would escape JARGON_VAULT_PATH" unless path.start_with?("#{root}#{File::SEPARATOR}")

      path
    end

    def filename
      "#{@insight.to_param}.md"
    end

    def display_path(path)
      Pathname.new(path).relative_path_from(Pathname.new(File.expand_path(@vault_path))).to_s
    rescue ArgumentError
      filename
    end

    def read_existing(path)
      return {} unless File.exist?(path)

      content = File.read(path)
      match = content.match(/\A---\s*\n(.*?)\n---\s*\n/m)
      return {} unless match

      YAML.safe_load(match[1], permitted_classes: [Date, Time], aliases: false) || {}
    end

    def contract_front_matter(existing)
      contract = {
        "type" => "insight",
        "title" => @insight.title.to_s.squish.presence,
        "id" => @insight.nanoid,
        "created" => @insight.created_at&.to_date || Date.current,
        "modified" => Date.current,
        "status" => existing["status"].presence_in(VALID_STATUSES) || "active",
        "origin" => "entailment",
        "tags" => merged_tags(existing),
        "style_guide" => self.class.style_guide,
        "reader" => self.class.reader,
        "source" => source_url,
        "source_title" => source_title,
        "evidence_label" => self.class.evidence_label
      }.compact

      # `writing_score` and its source are always present and stay empty
      # until the checker fills them. The other preserved keys
      # (dkr_relations, sbpi_dimensions, user additions) follow.
      scoring = { "writing_score" => existing["writing_score"], "writing_score_source" => existing["writing_score_source"] }
      contract.merge(scoring).merge(existing.except(*OWNED_KEYS, *scoring.keys))
    end

    def merged_tags(existing)
      (%w[insight entailment] + Array(existing["tags"])).map(&:to_s).uniq
    end

    def yaml_front_matter(front_matter)
      YAML.dump(front_matter).delete_prefix("---\n").gsub(/\n\.\.\.\s*\z/, "\n")
    end

    def body_markdown
      to_markdown_text(@insight.body).presence || @insight.title.to_s
    end

    def evidence_section
      snippet = to_markdown_text(@insight.snippet)
      return if snippet.blank?

      "## Evidence\n\n#{snippet}"
    end

    def to_markdown_text(text)
      text.to_s
          .gsub(%r{<strong>(.*?)</strong>}m, '**\1**')
          .gsub(/<[^>]+>/, "")
          .strip
    end

    def source_url
      @insight.article&.url.presence
    end

    def source_title
      @insight.article&.title.presence
    end
  end
end
