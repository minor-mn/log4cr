require "./spec_helper"

describe Log4cr::Level do
  it "orders levels by severity" do
    Log4cr::Level::ERROR.more_specific_than?(Log4cr::Level::WARN).should be_true
    Log4cr::Level::DEBUG.more_specific_than?(Log4cr::Level::INFO).should be_false
    Log4cr::Level::DEBUG.less_specific_than?(Log4cr::Level::INFO).should be_true
    (Log4cr::Level::FATAL < Log4cr::Level::TRACE).should be_true
    Log4cr::Level::INFO.in_range?(Log4cr::Level::ERROR, Log4cr::Level::DEBUG).should be_true
  end

  it "looks up levels by name" do
    Log4cr::Level.to_level("warn").should be(Log4cr::Level::WARN)
    Log4cr::Level.to_level("nope").should be(Log4cr::Level::DEBUG)
    Log4cr::Level.to_level("nope", Log4cr::Level::INFO).should be(Log4cr::Level::INFO)
    Log4cr::Level.value_of("Error").should be(Log4cr::Level::ERROR)
    expect_raises(ArgumentError) { Log4cr::Level.value_of("nope") }
  end

  it "registers custom levels" do
    notice = Log4cr::Level.for_name("notice", 350)
    notice.name.should eq("NOTICE")
    Log4cr::Level.for_name("NOTICE", 999).should be(notice)
    Log4cr::Level.value_of("notice").should be(notice)
    Log4cr::Level.values.index!(notice).should be > Log4cr::Level.values.index!(Log4cr::Level::WARN)
    expect_raises(ArgumentError) { Log4cr::Level.for_name("NEG", -1) }
  end

  it "ignores spaces around custom level names" do
    padded = Log4cr::Level.for_name(" padded ", 360)
    padded.name.should eq("PADDED")
    Log4cr::Level.get_level(" padded ").should be(padded)
  end
end
