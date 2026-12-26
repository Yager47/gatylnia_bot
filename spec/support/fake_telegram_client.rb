# Stands in for Telegram::Bot::Client in specs. Records every API call instead
# of making HTTP requests, and returns objects shaped like the real responses
# (send_message returns something with #message_id).
class FakeTelegramClient
  SentMessage = Struct.new(:message_id, keyword_init: true)

  # calls: every API call in order, as [method_name, params].
  attr_reader :sent_messages, :sent_photos, :edited_messages, :calls

  def initialize
    @sent_messages = []
    @sent_photos = []
    @profile_photos = {}
    @edited_messages = []
    @calls = []
    @next_message_id = 1000
  end

  def api
    self
  end

  def send_message(**params)
    @calls << [ :send_message, params ]
    @sent_messages << params
    @next_message_id += 1
    SentMessage.new(message_id: @next_message_id)
  end

  # Shaped like Telegram::Bot::Types::UserProfilePhotos: photos is a list of
  # photos, each a list of sizes.
  PhotoSize = Struct.new(:file_id, :width, :height, keyword_init: true)
  ProfilePhotos = Struct.new(:total_count, :photos, keyword_init: true)

  # user telegram id => [[PhotoSize, ...]]; set by specs, empty by default.
  attr_reader :profile_photos

  def get_user_profile_photos(**params)
    @calls << [ :get_user_profile_photos, params ]
    photos = @profile_photos.fetch(params[:user_id], [])
    ProfilePhotos.new(total_count: photos.size, photos: photos)
  end

  # photo: the upload (a Faraday::Multipart::FilePart).
  def send_photo(**params)
    @calls << [ :send_photo, params ]
    @sent_photos << params
    @next_message_id += 1
    SentMessage.new(message_id: @next_message_id)
  end

  def forward_message(**params)
    @calls << [ :forward_message, params ]
    @next_message_id += 1
    SentMessage.new(message_id: @next_message_id)
  end

  def edit_message_text(**params)
    @calls << [ :edit_message_text, params ]
    @edited_messages << params
    true
  end

  def delete_message(**params)
    @calls << [ :delete_message, params ]
    true
  end

  # file_path is the location to download from (https://core.telegram.org/bots/api#getfile).
  TelegramFile = Struct.new(:file_path, keyword_init: true)

  def get_file(**params)
    @calls << [ :get_file, params ]
    TelegramFile.new(file_path: "videos/file_#{params[:file_id]}.mp4")
  end

  def answer_callback_query(**params)
    @calls << [ :answer_callback_query, params ]
    true
  end

  def set_message_reaction(**params)
    @calls << [ :set_message_reaction, params ]
    true
  end

  def set_webhook(**params)
    @calls << [ :set_webhook, params ]
    true
  end

  def set_my_commands(**params)
    @calls << [ :set_my_commands, params ]
    true
  end

  def delete_webhook(**params)
    @calls << [ :delete_webhook, params ]
    true
  end
end

RSpec.configure do |config|
  config.before do
    @fake_telegram = FakeTelegramClient.new
    allow(TelegramClient).to receive(:build).and_return(@fake_telegram)

    # Fail loudly if a spec reaches OpenAI without stubbing it explicitly.
    allow(Ai).to receive(:reply_in).and_raise("Unstubbed Ai.reply_in call in spec")
    allow(Ai).to receive(:compose).and_raise("Unstubbed Ai.compose call in spec")
  end
end

module FakeTelegramClientHelper
  def fake_telegram
    @fake_telegram
  end
end

RSpec.configure { |config| config.include FakeTelegramClientHelper }
