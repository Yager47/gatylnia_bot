# What the year recaps' member cards share (Camerton::YearRecapCard,
# Gatylnia::YearRecapCard): a PNG (1080×1350, Telegram's portrait shape)
# drawn by ImageMagick, with the heading, the member's avatar (or initial),
# name and AI title at the top and a footer. Gold on black in Playfair
# Display (lib/fonts, SIL OFL), no emoji: the server has no colour emoji
# font. A subclass gives #heading and draws the rest in #body.
#
# `card` is a plain hash, so the job that sends it can draw it when its turn
# comes; all have "name", "telegram_id", "year" and "title". `avatar` is the
# path of their profile photo, or nil.
class YearRecapCardImage
  FONT = Rails.root.join("lib/fonts/PlayfairDisplay.ttf").to_s
  WIDTH = 1080
  HEIGHT = 1350
  GOLD = "#d4af37".freeze
  CREAM = "#f3e7c9".freeze
  MUTED = "#a08c5b".freeze
  BLACK = "#070707".freeze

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
    body(tool)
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
    text(tool, "#{heading} · #{@card['year']}", y: 45, size: 46, color: GOLD)
    @avatar ? photo(tool) : initial(tool)
    ring(tool)
    name(tool)
    text(tool, @card["title"].truncate(36), y: 362, size: 36, color: GOLD) if @card["title"].present?
  end

  def name(tool)
    text(tool, @card["name"].truncate(24), y: 270, size: 66, color: CREAM)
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
    text(tool, letter, y: AVATAR_TOP + 18, size: 72, color: BLACK)
  end

  def ring(tool)
    centre_x = WIDTH / 2
    centre_y = AVATAR_TOP + (AVATAR_SIZE / 2)
    tool.fill("none").stroke(GOLD).strokewidth(4).draw("circle #{centre_x},#{centre_y} #{centre_x},#{AVATAR_TOP - 2}")
    tool.stroke("none")
  end

  # [[value, label], ...] in a row, spread evenly over width.
  def number_row(tool, items, y:, size:, label_y:, label_size: 28, width: WIDTH)
    column = width / items.size

    items.each_with_index do |(value, label), index|
      offset = (column * index) + (column / 2) - (width / 2)
      text(tool, value, y: y, size: size, color: CREAM, x: offset)
      text(tool, label, y: label_y, size: label_size, color: MUTED, x: offset)
    end
  end

  # A bar per count, the tallest max_height high, with the count above it
  # and its label under it.
  def bars(tool, counts, labels, baseline:, max_height:, width: 60, gap: 24)
    tallest = [ counts.max, 1 ].max
    left = (WIDTH - (counts.size * width) - ((counts.size - 1) * gap)) / 2

    counts.zip(labels).each_with_index do |(count, label), index|
      x = left + (index * (width + gap))
      height = count.zero? ? 0 : [ (max_height * count / tallest.to_f).round, 4 ].max
      offset = x + (width / 2) - (WIDTH / 2)
      tool.fill(GOLD).draw("rectangle #{x},#{baseline - height} #{x + width},#{baseline}") if height.positive?
      text(tool, count.to_s, y: baseline - height - 40, size: 26, color: CREAM, x: offset) if count.positive?
      text(tool, label, y: baseline + 10, size: 28, color: MUTED, x: offset)
    end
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
