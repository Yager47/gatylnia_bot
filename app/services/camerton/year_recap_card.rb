module Camerton
  # A member's Camerton year recap card (see YearRecapCardImage): the main
  # numbers, how often they gave each score from 1 to 10, top artist and
  # styles. A missing item is left out.
  #
  # `card` is YearRecapMessages' hash: besides the shared keys, "scores",
  # "average", "streak_days", "achievements", "score_counts", "artist",
  # "styles".
  class YearRecapCard < YearRecapCardImage
    private

    def heading = "КАМЕРТОН"

    def body(tool)
      numbers(tool)
      text(tool, "ОЦІНКИ ВІД 1 ДО 10", y: 596, size: 28, color: MUTED)
      bars(tool, @card["score_counts"], (1..10).map(&:to_s), baseline: 960, max_height: 270)
      favourites(tool)
    end

    # Up to four: scores, average, the longest streak, achievements.
    def numbers(tool)
      items = [
        [ @card["scores"].to_s, Plural.word(@card["scores"], "оцінка", "оцінки", "оцінок") ],
        [ Formatting.score(@card["average"]), "середня" ],
        ([ @card["streak_days"].to_s, Plural.word(@card["streak_days"], "день серії", "дні серії", "днів серії") ] if @card["streak_days"]),
        ([ @card["achievements"].to_s, Plural.word(@card["achievements"], "ачівка", "ачівки", "ачівок") ] if @card["achievements"])
      ].compact
      number_row(tool, items, y: 425, size: 72, label_y: 522)
    end

    def favourites(tool)
      if @card["artist"].present?
        text(tool, "АРТИСТ РОКУ", y: 1040, size: 26, color: MUTED)
        text(tool, @card["artist"].truncate(34), y: 1076, size: 44, color: CREAM)
      end
      if @card["styles"].present?
        text(tool, "СТИЛІ", y: 1160, size: 26, color: MUTED)
        text(tool, @card["styles"].join(" · ").truncate(48), y: 1196, size: 34, color: CREAM)
      end
      line(tool, 1270)
    end
  end
end
