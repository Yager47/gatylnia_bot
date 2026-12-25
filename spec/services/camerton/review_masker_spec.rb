require "rails_helper"

RSpec.describe Camerton::ReviewMasker do
  let(:completions) { double("completions") }
  let(:client) { double("OpenAI::Client", chat: double(completions: completions)) }
  let(:release) { build(:release, :resolved, :album, artist: "Radiohead", title: "OK Computer") }
  let(:messages) { [ build(:review_message, text: " радіохед як завжди "), build(:review_message, text: "9/10") ] }

  def mask
    described_class.new(client: client).call(release: release, messages: messages)
  end

  it "sends the album and the replies joined by lines, and returns the masked text" do
    message = double(content: JSON.generate(text: " ▒▒▒ як завжди\n9/10 "))
    allow(completions).to receive(:create).and_return(double(choices: [ double(message: message) ]))

    expect(mask).to eq("▒▒▒ як завжди\n9/10")
    expect(completions).to have_received(:create) do |params|
      expect(params[:model]).to eq(OpenAiClient::CHAT_MODEL)
      expect(JSON.parse(params[:messages].last[:content])).to eq(
        "album" => { "artist" => "Radiohead", "title" => "OK Computer" },
        "review" => "радіохед як завжди\n9/10"
      )
    end
  end

  it "sends a song with its album, when that's known" do
    message = double(content: JSON.generate(text: "▒▒▒"))
    inputs = []
    allow(completions).to receive(:create) do |params|
      inputs << JSON.parse(params[:messages].last[:content])["song"]
      double(choices: [ double(message: message) ])
    end
    song = build(:release, :resolved, artist: "Radiohead", title: "Airbag", album_title: "OK Computer")

    [ song, build(:release, :resolved, artist: "Radiohead", title: "Airbag") ].each do |release|
      described_class.new(client: client).call(release: release, messages: messages)
    end

    expect(inputs).to eq([
      { "artist" => "Radiohead", "title" => "Airbag", "album" => "OK Computer" },
      { "artist" => "Radiohead", "title" => "Airbag" }
    ])
  end

  it "tells the model to hide every spelling and to change nothing else" do
    expect(described_class::PROMPT).to include("transliteration", "band members", "the album the song is on", "Change nothing else", described_class::MASK)
  end

  it "is nil when OpenAI fails or returns nothing" do
    allow(completions).to receive(:create).and_raise(OpenAI::Errors::APIConnectionError.new(url: URI("https://api.openai.com")))
    expect(mask).to be_nil

    allow(completions).to receive(:create).and_return(double(choices: [ double(message: double(content: '{"text":" "}')) ]))
    expect(mask).to be_nil
  end
end
