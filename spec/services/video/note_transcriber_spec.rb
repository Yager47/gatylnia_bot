require "rails_helper"

RSpec.describe Video::NoteTranscriber do
  let(:transcriptions) { double("transcriptions") }
  let(:uploads) { [] }

  before do
    allow(transcriptions).to receive(:create) { |file:, **| uploads << file; double(text: "привіт") }
    allow(OpenAI::Client).to receive(:new).and_return(double(audio: double(transcriptions: transcriptions)))
  end

  it "returns the transcript and closes the uploaded file" do
    Tempfile.create([ "note", ".mp4" ]) do |video|
      expect(described_class.call(video.path)).to eq("привіт")
    end

    expect(transcriptions).to have_received(:create).with(hash_including(model: "gpt-4o-mini-transcribe", language: "uk"))
    expect(uploads.first.content).to be_closed
  end

  it "keeps the file name of a video note" do
    Tempfile.create([ "note", ".mp4" ]) { |video| described_class.call(video.path) }

    expect(uploads.first.filename).to end_with(".mp4")
  end

  it "uploads a voice note's .oga as .ogg, which the model accepts" do
    Tempfile.create([ "voice", ".oga" ]) { |voice| described_class.call(voice.path) }

    expect(uploads.first.filename).to end_with(".ogg")
  end
end
