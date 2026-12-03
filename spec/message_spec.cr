require "./spec_helper"

private def fmt(pattern, *args)
  params = Array(Log4cr::ParameterizedMessage::Parameter).new
  args.each { |a| params << Log4cr::ParameterizedMessage.parameter(a) }
  Log4cr::ParameterizedMessage.new(pattern, params)
end

describe Log4cr::ParameterizedMessage do
  it "substitutes placeholders in order" do
    fmt("a={} b={}", 1, "x").formatted_message.should eq("a=1 b=x")
  end

  it "leaves surplus placeholders and ignores surplus args" do
    fmt("{} {} {}", 1).formatted_message.should eq("1 {} {}")
    fmt("{}", 1, 2).formatted_message.should eq("1")
  end

  it "handles escapes" do
    fmt("\\{} {}", 1).formatted_message.should eq("{} 1")
    fmt("\\\\{}", 1).formatted_message.should eq("\\1")
    fmt("C:\\dir {}", 1).formatted_message.should eq("C:\\dir 1")
  end

  it "renders nil" do
    fmt("v={}", nil).formatted_message.should eq("v=nil")
  end

  it "extracts a trailing exception as throwable" do
    ex = Exception.new("boom")
    msg = fmt("failed {}", 1, ex)
    msg.formatted_message.should eq("failed 1")
    msg.throwable.should be(ex)
  end

  it "formats an exception consumed by a placeholder" do
    msg = fmt("got {}", ArgumentError.new("bad"))
    msg.formatted_message.should eq("got ArgumentError: bad")
    msg.throwable.should be_nil
  end

  it "counts placeholders" do
    Log4cr::ParameterizedMessage.count_placeholders("{} \\{} {}").should eq(2)
  end
end

describe Log4cr::ObjectMessage do
  it "uses an exception as throwable" do
    ex = Exception.new("boom")
    msg = Log4cr::ObjectMessage.new(ex)
    msg.formatted_message.should eq("boom")
    msg.throwable.should be(ex)
  end
end
