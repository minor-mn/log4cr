module Log4cr
  # A log message, equivalent of `org.apache.logging.log4j.message.Message`.
  abstract class Message
    abstract def formatted_message : String

    # Exception carried by the message itself (if any).
    def throwable : Exception?
      nil
    end

    def to_s(io : IO) : Nil
      io << formatted_message
    end

    # `object.to_s`, or a description of the failure if that raises, so that
    # logging an object never raises into the application.
    protected def self.stringify(object) : String
      object.to_s
    rescue ex
      "[!!!#{object.class.name}=>#{ex.class.name}:#{ex.message}!!!]"
    end
  end

  # A plain string message; `{}` is not interpreted.
  class SimpleMessage < Message
    def initialize(@message : String)
    end

    def formatted_message : String
      @message
    end
  end

  # Wraps an arbitrary object. When the object is an `Exception` it is also
  # reported as the event's throwable (like Log4j's `ObjectMessage`).
  class ObjectMessage < Message
    getter throwable : Exception?
    @text : String

    def initialize(object)
      @text = Message.stringify(object)
      @throwable = object.as?(Exception)
    end

    def formatted_message : String
      @text
    end
  end

  # A message with `{}` placeholders, equivalent of `ParameterizedMessage`.
  #
  # * `{}` is replaced by the next parameter; surplus `{}` are left as is.
  # * A backslash escapes a placeholder: `\{}` renders a literal `{}`.
  # * If there are more parameters than placeholders and the last one is an
  #   `Exception`, it becomes the throwable instead of being formatted.
  class ParameterizedMessage < Message
    alias Parameter = String | Exception

    ESCAPE = '\\'

    getter pattern : String
    getter parameters : Array(Parameter)
    getter throwable : Exception?
    @formatted : String?

    def initialize(@pattern : String, parameters : Array(Parameter))
      if parameters.size > self.class.count_placeholders(pattern) && (last = parameters.last?).is_a?(Exception)
        @throwable = last
        parameters = parameters[0...-1]
      end
      @parameters = parameters
    end

    # Converts an arbitrary argument to a parameter, keeping exceptions intact.
    def self.parameter(value) : Parameter
      case value
      when Exception then value
      when Nil       then "nil"
      else                stringify(value)
      end
    end

    def formatted_message : String
      @formatted ||= String.build { |io| self.class.format(io, @pattern, @parameters) }
    end

    # Counts unescaped `{}` placeholders in *pattern*.
    def self.count_placeholders(pattern : String) : Int32
      count = 0
      scan(pattern) { |escapes, char| count += 1 if char.nil? && escapes.even? }
      count
    end

    # :nodoc:
    def self.format(io : IO, pattern : String, params : Array(Parameter)) : Nil
      index = 0
      trailing = scan(pattern) do |escapes, char|
        if char
          escapes.times { io << ESCAPE }
          io << char
        else
          (escapes // 2).times { io << ESCAPE }
          if escapes.even? && index < params.size
            write_param(io, params[index])
            index += 1
          else
            io << "{}"
          end
        end
      end
      trailing.times { io << ESCAPE }
    end

    # Walks *pattern*, yielding each item with the number of backslashes that
    # precede it: a literal character, or `nil` for a `{}` placeholder (an odd
    # number of backslashes escapes it). Returns the number of trailing
    # backslashes.
    private def self.scan(pattern : String, & : Int32, Char? ->) : Int32
      escapes = 0
      reader = Char::Reader.new(pattern)
      while reader.has_next?
        char = reader.current_char
        if char == ESCAPE
          escapes += 1
        else
          if char == '{' && reader.peek_next_char == '}'
            reader.next_char
            yield escapes, nil
          else
            yield escapes, char
          end
          escapes = 0
        end
        reader.next_char
      end
      escapes
    end

    private def self.write_param(io : IO, param : Parameter) : Nil
      case param
      in String    then io << param
      in Exception then io << param.class.name << ": " << param.message
      end
    end
  end
end
