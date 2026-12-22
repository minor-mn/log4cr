require "./spec_helper"

describe Log4cr::PatternLayout do
  it "renders basic converters" do
    render("%p|%level|%c|%logger|%m|%msg|%message|%t|%thread|%F|%L%n").should eq(
      "INFO|INFO|com.example.Foo|com.example.Foo|hello|hello|hello|main|main|foo.cr|42\n")
  end

  it "defaults to %m%n" do
    Log4cr::PatternLayout.new.to_serializable(make_event).should eq("hello\n")
  end

  it "handles literal percent and plain text" do
    render("100%% [%m]").should eq("100% [hello]")
  end

  it "applies format modifiers" do
    render("[%-7p]").should eq("[INFO   ]")
    render("[%7p]").should eq("[   INFO]")
    render("[%.3m]", make_event("abcdef")).should eq("[def]")
    render("[%.-3m]", make_event("abcdef")).should eq("[abc]")
    render("[%-5.10m]", make_event("ab")).should eq("[ab   ]")
  end

  it "renders logger precision" do
    render("%c{1}").should eq("Foo")
    render("%c{2}").should eq("example.Foo")
    render("%c{-1}").should eq("example.Foo")
    render("%c{1.}").should eq("c.e.Foo")
    render("%c{10}").should eq("com.example.Foo")
    event = make_event(logger: "MyApp::Db::Conn")
    render("%c{1}", event).should eq("Conn")
    render("%c{1.}", event).should eq("M::D::Conn")
  end

  it "renders dates" do
    render("%d").should eq("2026-03-04 05:06:07,089")
    render("%d{ISO8601}").should eq("2026-03-04T05:06:07,089")
    render("%d{ABSOLUTE}").should eq("05:06:07,089")
    render("%d{yyyy/MM/dd HH:mm:ss.SSS}").should eq("2026/03/04 05:06:07.089")
    render("%d{UNIX}").should eq(make_event.timestamp.to_unix.to_s)
    render("%d{UNIX_MILLIS}").should eq(make_event.timestamp.to_unix_ms.to_s)
    render("%d{HH:mm XXX}{Asia/Tokyo}").should eq("14:06 +09:00")
  end

  it "takes the longest known converter name and keeps the rest literal" do
    render("%msgX").should eq("helloX")
    render("%nfoo").should eq("\nfoo")
  end

  it "rejects unknown converters" do
    expect_raises(Log4cr::ConfigurationError, /%zz/) { Log4cr::PatternLayout.new("%zz") }
  end

  describe "exceptions" do
    it "appends the exception when the pattern has no throwable converter" do
      ex = begin
        raise ArgumentError.new("bad")
      rescue e
        e
      end
      out = render("%m%n", make_event(thrown: ex))
      lines = out.lines
      lines[0].should eq("hello")
      lines[1].should eq("ArgumentError: bad")
      lines[2].should start_with("\tat ")
    end

    it "does not append when disabled" do
      render("%m", make_event(thrown: Exception.new("x")), always_write_exceptions: false).should eq("hello")
    end

    it "supports %ex options and cause chains" do
      ex = Exception.new("outer", cause: Exception.new("inner"))
      render("%ex", make_event(thrown: ex)).should eq("Exception: outer\nCaused by: Exception: inner\n")
      render("%ex{short}", make_event(thrown: ex)).should eq("Exception: outer\n")
      render("%m%ex{none}", make_event(thrown: ex)).should eq("hello")
    end
  end
end

describe Log4cr::DateFormat do
  time = Time.local(2026, 1, 9, 0, 5, 3, nanosecond: 123_456_789, location: Time::Location::UTC)

  it "formats various letters" do
    Log4cr::DateFormat.new("yy M d H h a").format(time).should eq("26 1 9 0 12 AM")
    Log4cr::DateFormat.new("MMM MMMM EEE EEEE").format(time).should eq("Jan January Fri Friday")
    Log4cr::DateFormat.new("SSSSSS").format(time).should eq("123456")
    Log4cr::DateFormat.new("Z X z").format(time).should eq("+0000 Z UTC")
    Log4cr::DateFormat.new("yyyy-MM-dd'T'HH 'o''clock'").format(time).should eq("2026-01-09T00 o'clock")
  end

  it "rejects unsupported letters" do
    expect_raises(Log4cr::ConfigurationError) { Log4cr::DateFormat.new("Q") }
  end

  it "rejects unsupported Log4j specifiers that start with a supported name" do
    %w(%pid %processId %marker %mdc{a} %class %replace{%m}{a}{b} %notEmpty{%m} %tid %threadId).each do |pattern|
      expect_raises(Log4cr::ConfigurationError, /Unsupported conversion specifier/) { Log4cr::PatternLayout.new(pattern) }
    end
    render("%nfoo%mbar").should eq("\nfoohellobar")
  end

  it "reports out of range numbers as configuration errors" do
    expect_raises(Log4cr::ConfigurationError) { Log4cr::PatternLayout.new("%99999999999m") }
    expect_raises(Log4cr::ConfigurationError) { Log4cr::PatternLayout.new("%c{99999999999}") }
  end
end
