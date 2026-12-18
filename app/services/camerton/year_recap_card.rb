module Camerton
  # A member's year recap card as a PNG (1080×1350, Telegram's portrait
  # shape), drawn by ImageMagick: their avatar (or initial), name, the AI's
  # title for their year, the
  # main numbers, how often they gave each score from 1 to 10, top artist
  # and styles. Gold on black in Playfair Display (lib/fonts, SIL OFL), no
  # emoji: the server has no colour emoji font. A missing item is left out.
  #
  # `card` is YearRecapMessages' plain hash, so the job that sends it can
  # draw it when its turn comes: "name", "telegram_id", "year", "title",
  # "scores", "average", "streak_days", "achievements", "score_counts",
  # "artist", "styles". `avatar` is the path of their profile photo, or nil.
  class YearRecapCard
    FONT = Rails.root.join("lib/fonts/PlayfairDisplay.ttf").to_s
    WIDTH = 1080
    HEIGHT = 1350
    GOLD = "#d4af37".freeze
    CREAM = "#f3e7c9".freeze
    MUTED = "#a08c5b".freeze

    # The score bars: where they stand and how tall the tallest is.
    BAR_WIDTH = 60
    BAR_GAP = 24
    BAR_BASELINE = 960
    BAR_MAX_HEIGHT = 270

    # The round avatar under the header, centred.
    AVATAR_SIZE = 130
    AVATAR_TOP = 125

    # Text as -annotate takes it literally. ImageMagick would read text
    # starting with @ as a file and draw its contents (a pseudonym "@/app/..."
    # would put a server file on the card), and expands %-escapes and
    # backslashes; members, YouTube and Discogs write all of those.
    def self.literal(value)
      escaped = value.to_s.gsub("\\", "\\\\\\\\").gsub("%", "%%")
      escaped.start_with?("@") ? "\\#{escaped}" : escaped
    end

    def initialize(card, avatar: nil)
      @card = card
      @avatar = avatar
    end

    # Writes the PNG to path.
    def write(path)
      tool = MiniMagick::Tool.new(MiniMagick.imagemagick7? ? "magick" : "convert")
      tool.size("#{WIDTH}x#{HEIGHT}")
      tool << "gradient:#2b2110-#070707"
      tool.font(FONT)
      header(tool)
      numbers(tool)
      histogram(tool)
      favourites(tool)
      text(tool, "підсумки року", y: 1290, size: 26, color: MUTED)
      tool << "png:#{path}"
      tool.call
    rescue Encoding::CompatibilityError
      # mini_magick builds its error message from ImageMagick's raw stderr,
      # which breaks when that echoes Cyrillic text back.
      raise MiniMagick::Error, "ImageMagick failed drawing the card for #{@card['name']}"
    end

    private

    def header(tool)
      text(tool, "КАМЕРТОН · #{@card['year']}", y: 45, size: 46, color: GOLD)
      @avatar ? photo(tool) : initial(tool)
      ring(tool)
      text(tool, @card["name"].truncate(24), y: 270, size: 66, color: CREAM)
      text(tool, @card["title"].truncate(36), y: 362, size: 36, color: GOLD) if @card["title"].present?
    end

    # The profile photo, cropped square and cut round.
    def photo(tool)
      radius = AVATAR_SIZE / 2.0
      tool.stack do |avatar|
        avatar << @avatar.to_s
        avatar.resize("#{AVATAR_SIZE}x#{AVATAR_SIZE}^").gravity("center").extent("#{AVATAR_SIZE}x#{AVATAR_SIZE}").alpha("set")
        avatar.stack do |mask|
          mask.size("#{AVATAR_SIZE}x#{AVATAR_SIZE}") << "xc:none"
          mask.fill("white").draw("circle #{radius},#{radius} #{radius},0")
        end
        avatar.compose("DstIn").composite
      end
      tool.gravity("North").geometry("+0+#{AVATAR_TOP}").compose("Over").composite
    end

    # No photo: the first letter of their name in a gold circle.
    def initial(tool)
      centre_x = WIDTH / 2
      centre_y = AVATAR_TOP + (AVATAR_SIZE / 2)
      tool.fill(GOLD).draw("circle #{centre_x},#{centre_y} #{centre_x},#{AVATAR_TOP}")
      letter = @card["name"].to_s.delete_prefix("@").strip[0].to_s.upcase
      text(tool, letter, y: AVATAR_TOP + 18, size: 72, color: "#070707")
    end

    def ring(tool)
      centre_x = WIDTH / 2
      centre_y = AVATAR_TOP + (AVATAR_SIZE / 2)
      tool.fill("none").stroke(GOLD).strokewidth(4).draw("circle #{centre_x},#{centre_y} #{centre_x},#{AVATAR_TOP - 2}")
      tool.stroke("none")
    end

    # Up to four numbers in a row, spread evenly: scores, average, the
    # longest streak, achievements.
    def numbers(tool)
      items = [
        [ @card["scores"].to_s, Plural.word(@card["scores"], "оцінка", "оцінки", "оцінок") ],
        [ Formatting.score(@card["average"]), "середня" ],
        ([ @card["streak_days"].to_s, Plural.word(@card["streak_days"], "день серії", "дні серії", "днів серії") ] if @card["streak_days"]),
        ([ @card["achievements"].to_s, Plural.word(@card["achievements"], "ачівка", "ачівки", "ачівок") ] if @card["achievements"])
      ].compact
      column = WIDTH / items.size

      items.each_with_index do |(value, label), index|
        offset = (column * index) + (column / 2) - (WIDTH / 2)
        text(tool, value, y: 425, size: 72, color: CREAM, x: offset)
        text(tool, label, y: 522, size: 28, color: MUTED, x: offset)
      end
    end

    # A bar per score from 1 to 10, as tall as how often it was given,
    # with that count above it and the score under it.
    def histogram(tool)
      text(tool, "ОЦІНКИ ВІД 1 ДО 10", y: 596, size: 28, color: MUTED)
      counts = @card["score_counts"]
      tallest = [ counts.max, 1 ].max
      left = (WIDTH - (10 * BAR_WIDTH) - (9 * BAR_GAP)) / 2

      counts.each_with_index do |count, index|
        x = left + (index * (BAR_WIDTH + BAR_GAP))
        height = count.zero? ? 0 : [ (BAR_MAX_HEIGHT * count / tallest.to_f).round, 4 ].max
        offset = x + (BAR_WIDTH / 2) - (WIDTH / 2)
        tool.fill(GOLD).draw("rectangle #{x},#{BAR_BASELINE - height} #{x + BAR_WIDTH},#{BAR_BASELINE}") if height.positive?
        text(tool, count.to_s, y: BAR_BASELINE - height - 40, size: 26, color: CREAM, x: offset) if count.positive?
        text(tool, (index + 1).to_s, y: BAR_BASELINE + 10, size: 28, color: MUTED, x: offset)
      end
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

    def line(tool, y)
      tool.fill(GOLD).draw("rectangle #{(WIDTH / 2) - 100},#{y} #{(WIDTH / 2) + 100},#{y + 1}")
    end

    # Centred on x (pixels from the middle), its top at y.
    def text(tool, value, y:, size:, color:, x: 0)
      tool.gravity("North").pointsize(size).fill(color)
      tool.annotate(format("%+d%+d", x, y), self.class.literal(value))
    end
  end
end
