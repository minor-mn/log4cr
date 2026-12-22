module Log4cr
  # Writes to a file, equivalent of Log4j's `FileAppender`.
  #
  # The file (and missing parent directories) is opened on `start` and closed
  # on `stop`. With `append: false` the file is truncated when first opened; an
  # appender started again after `stop` continues the file.
  class FileAppender < OutputStreamAppender
    getter file_name : String
    getter? append : Bool
    @opened_before = false

    def initialize(name : String, @file_name : String, layout : Layout = PatternLayout.new, *, @append : Bool = true, immediate_flush : Bool = true)
      super(name, nil, layout, immediate_flush: immediate_flush)
    end

    def start : Nil
      @mutex.synchronize do
        @io ||= open_file(@append || @opened_before)
        @opened_before = true
      end
      super
    end

    def stop : Nil
      super
    ensure
      @mutex.synchronize { close_file }
    end

    # Opens the file, creating missing parent directories; called with the mutex held.
    private def open_file(append : Bool) : File
      Dir.mkdir_p(File.dirname(@file_name))
      File.new(@file_name, append ? "a" : "w")
    end

    # Called with the mutex held.
    private def close_file : Nil
      @io.try &.close
    ensure
      @io = nil
    end
  end
end
