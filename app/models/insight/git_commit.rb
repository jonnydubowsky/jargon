# frozen_string_literal: true

require "open3"

class Insight
  # Commits the saved vault note into the vault's git repository — one local
  # commit per save, only when the note content changed. NEVER pushes: remote
  # publishing is a future opt-in that stays off unless the user asks for it
  # (docs/INSIGHT_SAVE_SPEC.md). Skips cleanly when the vault is not a git
  # repository or the note has not been written.
  class GitCommit
    Result = Data.define(:status, :path, :commit_sha, :detail) do
      def committed? = status == :committed
      def unchanged? = status == :unchanged
      def skipped? = status == :skipped
      def error? = status == :error
    end

    class << self
      def key = :git
      def label = "Git"
      def configured? = VaultNote.vault_path.present? && git_root.present?

      def git_root(vault = VaultNote.vault_path)
        return if vault.blank?

        out, status = Open3.capture2e("git", "-C", File.expand_path(vault), "rev-parse", "--show-toplevel")
        status.success? ? out.strip.presence : nil
      rescue SystemCallError
        nil
      end

      def error_result(detail) = Result.new(status: :error, path: nil, commit_sha: nil, detail:)
    end

    # `verb` names what changed the note in the commit subject: a save, or a
    # writing score recorded after one.
    def initialize(insight, vault_path: VaultNote.vault_path, folder: VaultNote.insights_folder, verb: "save")
      @insight = insight
      @vault_path = vault_path
      @folder = folder
      @verb = verb
    end

    def save
      root = self.class.git_root(@vault_path)
      return skipped("Git skipped (vault is not configured or is not a git repository).") if @vault_path.blank? || root.blank?

      note = note_path
      return skipped("Git skipped (vault note not written yet).") unless File.exist?(note)

      # realpath both sides: macOS temp vaults sit under /var -> /private/var,
      # and git reports the physical path.
      relative = Pathname.new(File.realpath(note)).relative_path_from(Pathname.new(File.realpath(root))).to_s
      return Result.new(status: :unchanged, path: relative, commit_sha: nil, detail: "Git unchanged (#{relative}).") unless changed?(root, relative)

      stage_and_commit(root, relative)
    rescue SystemCallError, ArgumentError => e
      Rails.logger.error("Insight::GitCommit failed for #{@insight.nanoid}: #{e.class}: #{e.message}")
      self.class.error_result("Git save failed.")
    end

    private

    def skipped(detail)
      Result.new(status: :skipped, path: nil, commit_sha: nil, detail:)
    end

    def note_path
      File.expand_path(File.join(*[@folder.presence, "#{@insight.to_param}.md"].compact), File.expand_path(@vault_path))
    end

    def changed?(root, relative)
      out, status = Open3.capture2e("git", "-C", root, "status", "--porcelain", "--", relative)
      status.success? && out.strip.present?
    end

    def stage_and_commit(root, relative)
      add_out, add_status = Open3.capture2e("git", "-C", root, "add", "--", relative)
      return command_failed("add", add_out) unless add_status.success?

      message = "#{@verb}(insight): #{@insight.title.to_s.squish.truncate(72)}"
      commit_out, commit_status = Open3.capture2e("git", "-C", root, "commit", "-m", message, "--", relative)
      return command_failed("commit", commit_out) unless commit_status.success?

      sha, = Open3.capture2e("git", "-C", root, "rev-parse", "--short", "HEAD")

      Result.new(status: :committed, path: relative, commit_sha: sha.strip.presence,
                 detail: "Committed #{relative} (#{sha.strip}).")
    end

    def command_failed(command, output)
      Rails.logger.error("Insight::GitCommit git #{command} failed for #{@insight.nanoid}: #{output}")
      Result.new(status: :error, path: nil, commit_sha: nil, detail: "Git #{command} failed (see logs; check git identity).")
    end
  end
end
