module Log4cr
  # Formats `Time` using Java `SimpleDateFormat`/`DateTimeFormatter` style
  # patterns, e.g. `yyyy-MM-dd HH:mm:ss.SSS`.
  #
  # Supported letters: `y M d D E u a H k h K m s S Z X z`. Text in single
  # quotes is literal; `''` is a single quote.
  class DateFormat
    record Literal, text : String
    record Field, letter : Char, count : Int32
    alias Token = Literal | Field

    SUPPORTED = {'y', 'M', 'd', 'D', 'E', 'u', 'a', 'H', 'k', 'h', 'K', 'm', 's', 'S', 'Z', 'X', 'z'}
    MONTHS    = %w(January February March April May June July August September October November December)

    getter pattern : String
    @tokens : Array(Token)

    def initialize(@pattern : String)
      @tokens = parse(@pattern)
    end

    def format(time : Time) : String
      String.build { |io| format(time, io) }
    end

    def format(time : Time, io : IO) : Nil
      @tokens.each do |token|
        case token
        in Literal then io << token.text
        in Field   then format_field(token.letter, token.count, time, io)
        end
      end
    end

    private def parse(pattern : String) : Array(Token)
      tokens = [] of Token
      literal = [] of Char
      chars = pattern.chars
      i = 0
      while i < chars.size
        char = chars[i]
        if char == '\''
          if chars[i + 1]? == '\''
            literal << '\''
            i += 2
            next
          end
          i += 1
          loop do
            raise ConfigurationError.new("Unterminated quote in date pattern: #{pattern}") if i >= chars.size
            if chars[i] == '\''
              break unless chars[i + 1]? == '\''
              i += 1
            end
            literal << chars[i]
            i += 1
          end
          i += 1
        elsif char.ascii_letter?
          raise ConfigurationError.new("Unsupported date pattern letter '#{char}' in: #{pattern}") unless SUPPORTED.includes?(char)
          j = i
          while j < chars.size && chars[j] == char
            j += 1
          end
          unless literal.empty?
            tokens << Literal.new(literal.join)
            literal.clear
          end
          tokens << Field.new(char, j - i)
          i = j
        else
          literal << char
          i += 1
        end
      end
      tokens << Literal.new(literal.join) unless literal.empty?
      tokens
    end

    private def format_field(letter : Char, count : Int32, time : Time, io : IO) : Nil
      case letter
      when 'y' then count == 2 ? pad(io, time.year % 100, 2) : pad(io, time.year, count)
      when 'M'
        case count
        when 1, 2 then pad(io, time.month, count)
        when 3    then io << MONTHS[time.month - 1][0, 3]
        else           io << MONTHS[time.month - 1]
        end
      when 'd' then pad(io, time.day, count)
      when 'D' then pad(io, time.day_of_year, count)
      when 'E'
        name = time.day_of_week.to_s
        io << (count >= 4 ? name : name[0, 3])
      when 'u' then pad(io, time.day_of_week.value, count)
      when 'a' then io << (time.hour < 12 ? "AM" : "PM")
      when 'H' then pad(io, time.hour, count)
      when 'k' then pad(io, time.hour == 0 ? 24 : time.hour, count)
      when 'h' then pad(io, time.hour % 12 == 0 ? 12 : time.hour % 12, count)
      when 'K' then pad(io, time.hour % 12, count)
      when 'm' then pad(io, time.minute, count)
      when 's' then pad(io, time.second, count)
      when 'S'
        if count <= 9
          pad(io, time.nanosecond // (10_i32 ** (9 - count)), count)
        else
          pad(io, time.nanosecond, 9)
          (count - 9).times { io << '0' }
        end
      when 'Z' then write_offset(io, time.offset, colon: false, minutes: true)
      when 'X'
        if time.offset == 0
          io << 'Z'
        else
          write_offset(io, time.offset, colon: count >= 3, minutes: count >= 2)
        end
      when 'z' then io << time.zone.name
      end
    end

    private def pad(io : IO, value : Int, width : Int32) : Nil
      digits = 1
      n = value
      while n >= 10
        n //= 10
        digits += 1
      end
      (width - digits).times { io << '0' } if width > digits
      io << value
    end

    private def write_offset(io : IO, offset : Int32, *, colon : Bool, minutes : Bool) : Nil
      io << (offset < 0 ? '-' : '+')
      abs = offset.abs
      pad(io, abs // 3600, 2)
      return unless minutes
      io << ':' if colon
      pad(io, (abs % 3600) // 60, 2)
    end
  end
end
