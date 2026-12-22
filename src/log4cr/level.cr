module Log4cr
  # Logging level, equivalent of `org.apache.logging.log4j.Level`.
  #
  # Lower `int_level` means more severe ("more specific"). Custom levels can be
  # registered with `Level.for_name`.
  class Level
    include Comparable(Level)

    getter name : String
    getter int_level : Int32

    private def initialize(@name : String, @int_level : Int32)
    end

    OFF   = new("OFF", 0)
    FATAL = new("FATAL", 100)
    ERROR = new("ERROR", 200)
    WARN  = new("WARN", 300)
    INFO  = new("INFO", 400)
    DEBUG = new("DEBUG", 500)
    TRACE = new("TRACE", 600)
    ALL   = new("ALL", Int32::MAX)

    @@registry : Hash(String, Level) = {
      "OFF" => OFF, "FATAL" => FATAL, "ERROR" => ERROR, "WARN" => WARN,
      "INFO" => INFO, "DEBUG" => DEBUG, "TRACE" => TRACE, "ALL" => ALL,
    }
    @@mutex = Mutex.new

    # Returns the level registered under *name*, creating it with *int_level*
    # if it does not exist yet (like `Level.forName`).
    def self.for_name(name : String, int_level : Int32) : Level
      raise ArgumentError.new("Illegal level int_level less than zero: #{int_level}") if int_level < 0
      key = name.strip.upcase
      @@mutex.synchronize do
        @@registry[key] ||= new(key, int_level)
      end
    end

    # Returns the level named *name* (case-insensitive), or *default* if unknown
    # (like `Level.toLevel`).
    def self.to_level(name : String?, default : Level = DEBUG) : Level
      return default unless name
      get_level(name) || default
    end

    # Returns the level named *name* (case-insensitive), or `nil`.
    def self.get_level(name : String) : Level?
      @@mutex.synchronize { @@registry[name.strip.upcase]? }
    end

    # Returns the level named *name*, raising `ArgumentError` if unknown
    # (like `Level.valueOf`).
    def self.value_of(name : String) : Level
      get_level(name) || raise ArgumentError.new("Unknown level: #{name}")
    end

    # All registered levels, most severe first.
    def self.values : Array(Level)
      @@mutex.synchronize { @@registry.values }.sort!
    end

    def <=>(other : Level)
      int_level <=> other.int_level
    end

    def ==(other : Level)
      same?(other)
    end

    def hash(hasher)
      object_id.hash(hasher)
    end

    # `true` if this level is as severe or more severe than *other*.
    def more_specific_than?(other : Level) : Bool
      int_level <= other.int_level
    end

    # `true` if this level is as severe or less severe than *other*.
    def less_specific_than?(other : Level) : Bool
      int_level >= other.int_level
    end

    # `true` if this level lies between *min_level* and *max_level* (inclusive).
    def in_range?(min_level : Level, max_level : Level) : Bool
      int_level >= min_level.int_level && int_level <= max_level.int_level
    end

    def to_s(io : IO) : Nil
      io << name
    end

    def inspect(io : IO) : Nil
      io << "Log4cr::Level::" << name
    end
  end
end
