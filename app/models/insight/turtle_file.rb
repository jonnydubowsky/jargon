# frozen_string_literal: true

class Insight
  # Writes the saved note's front matter as RDF beside the note: `{slug}.ttl`
  # next to `{slug}.md` (docs/INSIGHT_SAVE_SPEC.md, "RDF-star / SHACL
  # integration"). Scalar keys become literals on the insight, and each
  # `dkr_relations` entry becomes a triple plus an RDF-star annotation.
  class TurtleFile
    Result = Data.define(:status, :path, :detail) do
      def written? = status == :written
      def skipped? = status == :skipped
      def error? = status == :error
    end

    VOCABULARY = "https://shuriq.com/ns/"
    INSIGHT_BASE = "https://totem.shur.ai/insights/"
    CONCEPT_BASE = "https://totem.shur.ai/concepts/"

    # The closed relation vocabulary. A relation with any other code is
    # dropped rather than turned into a predicate nobody defined.
    RELATION_CODES = %w[isA partOf hasAttribute relatedTo dependentOn causes locatedIn occursAt derivedFrom opposes].freeze

    PREDICATE_KEY = /\A[a-z][a-z0-9_]*\z/

    class << self
      def key = :turtle
      def label = "Turtle"
      def configured? = VaultNote.vault_path.present?
      def error_result(detail) = Result.new(status: :error, path: nil, detail:)
      def path_for(note_path) = note_path.sub(/\.md\z/, ".ttl")
    end

    def initialize(insight, vault_path: VaultNote.vault_path, folder: VaultNote.insights_folder)
      @insight = insight
      @note = VaultNote.new(insight, vault_path:, folder:)
    end

    def save
      note_path = @note.saved_path
      return Result.new(status: :skipped, path: nil, detail: "Turtle skipped (note not saved to a vault).") if note_path.nil?

      path = self.class.path_for(note_path)
      File.write(path, to_turtle)

      Result.new(status: :written, path:, detail: "Wrote #{File.basename(path)}.")
    rescue SystemCallError, ArgumentError, Psych::Exception => e
      Rails.logger.error("Insight::TurtleFile failed for #{@insight.nanoid}: #{e.class}: #{e.message}")
      self.class.error_result("Turtle export failed.")
    end

    # Rewrites the file after the note changed, but only where an earlier save
    # already put one.
    def refresh
      note_path = @note.saved_path
      save if note_path && File.exist?(self.class.path_for(note_path))
    end

    def to_turtle
      front_matter = @note.front_matter
      blocks = [prefixes, description(front_matter), *relations(front_matter)]

      "#{blocks.join("\n\n")}\n"
    end

    private

    def prefixes
      "@prefix shuriq: <#{VOCABULARY}> .\n@prefix xsd: <http://www.w3.org/2001/XMLSchema#> ."
    end

    def subject
      "<#{INSIGHT_BASE}#{@insight.nanoid}>"
    end

    def description(front_matter)
      statements = front_matter.filter_map { |key, value| statement(key, value) }

      "#{subject} a shuriq:Insight#{statements.map { |s| " ;\n    #{s}" }.join} ."
    end

    def statement(key, value)
      return if key == "type" || key.start_with?("dkr_") || !key.match?(PREDICATE_KEY)

      objects = Array.wrap(value).filter_map { |item| object(key, item) }
      return if objects.empty?

      name = value.is_a?(Array) ? key.singularize : key
      "shuriq:#{name.camelize(:lower)} #{objects.join(', ')}"
    end

    def object(key, value)
      case value
      when nil, Hash, Array then nil
      when Date then %("#{value.iso8601}"^^xsd:date)
      when true, false then %("#{value}"^^xsd:boolean)
      when Integer then %("#{value}"^^xsd:integer)
      when Numeric then %("#{value}"^^xsd:decimal)
      else key == "source" && iri?(value.to_s) ? "<#{value}>" : literal(value)
      end
    end

    def relations(front_matter)
      Array.wrap(front_matter["dkr_relations"]).filter_map do |relation|
        next unless relation.is_a?(Hash) && RELATION_CODES.include?(relation["code"])

        target = concept(relation["to"])
        next if target.nil?

        triple = "#{subject} shuriq:#{relation['code']} #{target}"
        annotations = { "note" => relation["note"], "evidenceLabel" => front_matter["evidence_label"] }.compact_blank
        annotated = annotations.map { |name, value| "shuriq:#{name} #{literal(value)}" }.join(" ;\n    ")

        annotations.empty? ? "#{triple} ." : "#{triple} .\n<< #{triple} >> #{annotated} ."
      end
    end

    # `[[Agentic UI|shown as]]` names the concept note the relation points at.
    def concept(wikilink)
      slug = wikilink.to_s.delete_prefix("[[").delete_suffix("]]").split("|").first.to_s.parameterize
      "<#{CONCEPT_BASE}#{slug}>" if slug.present?
    end

    def iri?(value)
      value.match?(%r{\Ahttps?://[^\s<>"{}|\\^`]+\z})
    end

    def literal(value)
      escaped = value.to_s.gsub("\\") { "\\\\" }.gsub('"') { '\\"' }.gsub("\n", "\\n").gsub("\r", "\\r").gsub("\t", "\\t")
      %("#{escaped}")
    end
  end
end
