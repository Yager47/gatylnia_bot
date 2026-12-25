module Gatylnia
  # Which words the members logged their gatos with, for the year recap.
  # Works on rows already loaded, so it runs no queries.
  class GatoWords
    TOP = 5
    # With fewer gatos than this, a favourite word is just chance.
    MIN_GATOS = 10

    # rows: [[user_id, message], ...], the message as it was typed. "Гатю" and
    # "гатю" are one word; a gato without a message isn't counted.
    def initialize(rows)
      @rows = rows.filter_map { |user_id, message| [ user_id, message.downcase ] if message.present? }
    end

    # Plain JSON. Ties go in alphabetical order.
    def to_h
      words = ranked(@rows.map(&:last))
      {
        "different" => words.size,
        "top" => words.first(TOP).map { |word, total| { "word" => word, "total" => total } },
        "members" => members
      }
    end

    private

    # Each one's favourite word, its share of their gatos in percent and how
    # many different words they used; the most devoted to their word first.
    def members
      rows = @rows.group_by(&:first).filter_map do |user_id, own|
        next if own.size < MIN_GATOS

        words = ranked(own.map(&:last))
        favourite, total = words.first
        { "user_id" => user_id, "favourite" => favourite, "share" => (total * 100.0 / own.size).round, "different" => words.size }
      end
      rows.sort_by { |row| [ -row["share"], row["user_id"] ] }
    end

    def ranked(words)
      words.tally.sort_by { |word, total| [ -total, word ] }
    end
  end
end
