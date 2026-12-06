# frozen_string_literal: true

class Insight
  module WritingScorer
    # Stands in for the Jev writing checker. It calls no model and loads no
    # weights; it reports that there is no score.
    class Stub
      def score(_text)
        nil
      end
    end
  end
end
