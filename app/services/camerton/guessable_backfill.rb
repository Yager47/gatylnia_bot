module Camerton
  # Asks the AI whether old reviews it found nothing musical in (no score, no
  # summary) are still worth a round of "вгадай реліз": a joke about the
  # cover, say. New reviews get this when scored (ReviewScoring). Only
  # guessable changes. One short AI call per review; safe to stop and run
  # again.
  class GuessableBackfill
    def self.reviews
      long_enough = ReviewMessage.group(:review_id)
        .having("SUM(cardinality(regexp_split_to_array(trim(review_messages.text), '\\s+'))) >= ?", GuessRelease::MIN_WORDS)
        .select(:review_id)
      Review.where(score: nil, summary: nil, guessable: nil, id: long_enough)
    end

    def initialize(analyzer: FeedbackAnalyzer.new)
      @analyzer = analyzer
    end

    # Yields each review once marked.
    def call
      self.class.reviews.includes(:release, :messages).find_each do |review|
        result = @analyzer.call(release: review.release, messages: review.messages.sort_by(&:sent_at))
        review.update!(guessable: result.guessable)
        yield review if block_given?
      end
    end
  end
end
