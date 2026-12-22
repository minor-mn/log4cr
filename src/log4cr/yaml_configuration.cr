require "json"
require "libyaml"

module Log4cr
  # Configuration read from YAML in the same structure as `log4j2.yaml`.
  # Keys are case-insensitive. Keys that are not supported, and `${...}` (which is
  # not substituted), are reported on STDERR and otherwise ignored.
  #
  # ```yaml
  # Configuration:
  #   Appenders:
  #     Console:
  #       name: Console
  #       target: SYSTEM_OUT
  #       PatternLayout:
  #         pattern: "%d{HH:mm:ss.SSS} [%t] %-5level %logger{36} - %msg%n"
  #     File:                     # a list when there are several of one type
  #       - name: File
  #         fileName: logs/app.log
  #         append: true
  #         PatternLayout:
  #           pattern: "%d %p %c - %m%n"
  #       - name: Json
  #         fileName: logs/app.ndjson
  #         JsonLayout:
  #           locationInfo: true
  #           KeyValuePair:
  #             - key: service
  #               value: api
  #     RollingFile:
  #       name: Rolling
  #       fileName: logs/rolling.log
  #       filePattern: "logs/rolling-%i.log.gz"
  #       Policies:
  #         SizeBasedTriggeringPolicy:
  #           size: 10 MB
  #       DefaultRolloverStrategy:
  #         max: 5
  #   Loggers:
  #     Root:
  #       level: info
  #       AppenderRef:
  #         ref: Console
  #     Logger:
  #       - name: MyApp::Db
  #         level: debug
  #         additivity: false
  #         AppenderRef:
  #           - ref: File
  #             level: info
  # ```
  class YamlConfiguration < Configuration
    getter source : String?

    def self.from_file(path : String | Path) : YamlConfiguration
      new(File.read(path), path.to_s)
    end

    def initialize(yaml : String, @source : String? = nil)
      super()
      root = get(parse(yaml), "Configuration") || raise ConfigurationError.new("Missing top-level 'Configuration' key")
      check_keys(root, "Configuration", "Appenders", "Loggers", "status", "name")

      if appenders = get(root, "Appenders")
        (appenders.as_h? || raise ConfigurationError.new("'Appenders' must be a mapping")).each do |type, specs|
          list(specs).each { |spec| add_appender(build_appender(type, spec)) }
        end
      end

      if loggers = get(root, "Loggers")
        check_keys(loggers, "Loggers", "Root", "Logger")
        if spec = get(loggers, "Root")
          check_keys(spec, "Root logger", "level", "AppenderRef")
          if level = level(spec)
            root_logger.level = level
          end
          attach_appenders(root_logger, spec)
        end

        list(get(loggers, "Logger")).each do |spec|
          config = LoggerConfig.new(required(spec, "name", "Logger"), level(spec), additive: bool(spec, "additivity", true))
          check_keys(spec, "Logger '#{config.name}'", "name", "level", "additivity", "AppenderRef")
          attach_appenders(config, spec)
          add_logger(config)
        end
      end
    end

    private def parse(yaml : String) : JSON::Any
      Libyaml.to_json_any(yaml)
    rescue ex : Libyaml::Error
      raise ConfigurationError.new("Invalid YAML: #{ex.message}", cause: ex)
    end

    # Warns about the keys of *node* that are not in *known*.
    private def check_keys(node : JSON::Any, owner : String, *known : String) : Nil
      node.as_h?.try &.each_key do |key|
        next if known.any? { |name| name.compare(key, case_insensitive: true) == 0 }
        Log4cr.status_warn("#{owner}: '#{key}' is not supported and is ignored")
      end
    end

    private def build_appender(type : String, spec : JSON::Any) : Appender
      name = required(spec, "name", "#{type} appender")
      owner = "#{type} appender '#{name}'"
      layout = build_layout(spec)
      immediate_flush = bool(spec, "immediateFlush", true)
      case type.downcase
      when "console"
        check_keys(spec, owner, "name", "PatternLayout", "JsonLayout", "immediateFlush", "target")
        target = ConsoleAppender::Target.from_string(string(spec, "target") || "SYSTEM_OUT")
        ConsoleAppender.new(name, layout, target: target, immediate_flush: immediate_flush)
      when "file"
        check_keys(spec, owner, "name", "PatternLayout", "JsonLayout", "immediateFlush", "fileName", "append")
        FileAppender.new(name, required(spec, "fileName", owner), layout,
          append: bool(spec, "append", true), immediate_flush: immediate_flush)
      when "rollingfile"
        check_keys(spec, owner, "name", "PatternLayout", "JsonLayout", "immediateFlush", "fileName", "append",
          "filePattern", "Policies", "SizeBasedTriggeringPolicy", "DefaultRolloverStrategy")
        RollingFileAppender.new(name, required(spec, "fileName", owner), required(spec, "filePattern", owner), layout,
          policy: build_triggering_policy(owner, spec), strategy: build_rollover_strategy(spec),
          append: bool(spec, "append", true), immediate_flush: immediate_flush)
      else
        raise ConfigurationError.new("Unknown appender type: #{type}")
      end
    end

    private def build_layout(spec : JSON::Any) : Layout
      if json = get(spec, "JsonLayout")
        return build_json_layout(json)
      end
      node = get(spec, "PatternLayout")
      return PatternLayout.new unless node
      if pattern = node.as_s?
        return PatternLayout.new(pattern)
      end
      check_keys(node, "PatternLayout", "pattern", "alwaysWriteExceptions")
      PatternLayout.new(string(node, "pattern") || PatternLayout::DEFAULT_CONVERSION_PATTERN,
        always_write_exceptions: bool(node, "alwaysWriteExceptions", true))
    end

    # `JsonLayout` attributes, plus `KeyValuePair` entries (`{key: ..., value: ...}`) as additional fields.
    private def build_json_layout(node : JSON::Any) : JsonLayout
      check_keys(node, "JsonLayout", "locationInfo", "includeStacktrace", "stacktraceAsString",
        "includeTimeMillis", "timestampFormat", "KeyValuePair")
      fields = {} of String => String
      list(get(node, "KeyValuePair")).each do |pair|
        check_keys(pair, "KeyValuePair", "key", "value")
        fields[required(pair, "key", "KeyValuePair")] = string(pair, "value") || ""
      end
      JsonLayout.new(
        location_info: bool(node, "locationInfo", false),
        include_stacktrace: bool(node, "includeStacktrace", true),
        stacktrace_as_string: bool(node, "stacktraceAsString", false),
        include_time_millis: bool(node, "includeTimeMillis", false),
        timestamp_format: string(node, "timestampFormat"),
        additional_fields: fields)
    end

    # `SizeBasedTriggeringPolicy` either under `Policies` or directly under the appender.
    private def build_triggering_policy(owner : String, spec : JSON::Any) : SizeBasedTriggeringPolicy
      get(spec, "Policies").try { |policies| check_keys(policies, "#{owner} Policies", "SizeBasedTriggeringPolicy") }
      node = get(get(spec, "Policies"), "SizeBasedTriggeringPolicy") || get(spec, "SizeBasedTriggeringPolicy")
      raise ConfigurationError.new("#{owner} requires a SizeBasedTriggeringPolicy") unless node
      check_keys(node, "SizeBasedTriggeringPolicy", "size")
      string(node, "size").try { |size| SizeBasedTriggeringPolicy.new(size) } || SizeBasedTriggeringPolicy.new
    end

    private def build_rollover_strategy(spec : JSON::Any) : DefaultRolloverStrategy
      node = get(spec, "DefaultRolloverStrategy")
      return DefaultRolloverStrategy.new unless node
      check_keys(node, "DefaultRolloverStrategy", "max", "min", "fileIndex")
      DefaultRolloverStrategy.new(
        max: integer(node, "max") || DefaultRolloverStrategy::DEFAULT_MAX,
        min: integer(node, "min") || 1,
        file_index: string(node, "fileIndex").try { |v| DefaultRolloverStrategy::FileIndex.from_string(v) } ||
                    DefaultRolloverStrategy::FileIndex::Max)
    end

    # Attaches the appenders named by `AppenderRef` (a name, a mapping with
    # `ref` and optional `level`, or a list of either).
    private def attach_appenders(config : LoggerConfig, spec : JSON::Any) : Nil
      list(get(spec, "AppenderRef")).each do |ref|
        if name = ref.as_s?
          config.add_appender(appender(name))
        else
          check_keys(ref, "AppenderRef", "ref", "level")
          config.add_appender(appender(required(ref, "ref", "AppenderRef")), level(ref))
        end
      end
    end

    private def level(node : JSON::Any?) : Level?
      string(node, "level").try do |name|
        Level.get_level(name) || raise ConfigurationError.new("Unknown level: #{name}")
      end
    end

    private def required(node : JSON::Any?, key : String, owner : String) : String
      string(node, key) || raise ConfigurationError.new("#{owner} requires '#{key}'")
    end

    private def integer(node : JSON::Any?, key : String) : Int32?
      value = string(node, key) || return nil
      value.to_i? || raise ConfigurationError.new("'#{key}' must be an integer: #{value}")
    end

    private def get(node : JSON::Any?, key : String) : JSON::Any?
      hash = node.try(&.as_h?) || return nil
      hash.each do |k, v|
        return v if k.compare(key, case_insensitive: true) == 0
      end
      nil
    end

    private def list(node : JSON::Any?) : Array(JSON::Any)
      return [] of JSON::Any if node.nil? || node.raw.nil?
      node.as_a? || [node]
    end

    private def string(node : JSON::Any?, key : String) : String?
      value = get(node, key)
      return nil if value.nil? || value.raw.nil?
      text = value.raw.to_s
      Log4cr.status_warn("Property substitution is not supported: '#{key}' is used as is: #{text}") if text.includes?("${")
      text
    end

    private def bool(node : JSON::Any?, key : String, default : Bool) : Bool
      value = string(node, key)
      return default unless value
      case value.downcase
      when "true"  then true
      when "false" then false
      else              raise ConfigurationError.new("'#{key}' must be true or false: #{value}")
      end
    end
  end
end
