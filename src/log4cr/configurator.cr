module Log4cr
  # Programmatic control of the global configuration, equivalent of Log4j's
  # `Configurator`.
  module Configurator
    # Installs *config* as the active configuration.
    def self.configure(config : Configuration) : LoggerContext
      LogManager.install(config)
    end

    # Loads a YAML configuration file and installs it.
    def self.configure(path : String | Path) : LoggerContext
      configure(YamlConfiguration.from_file(path))
    end

    def self.set_level(name : String, level : Level?) : Nil
      LogManager.context.set_level(name, level)
    end

    def self.set_level(type : Class, level : Level?) : Nil
      set_level(type.name, level)
    end

    def self.set_level(levels : Hash(String, Level)) : Nil
      levels.each { |name, level| set_level(name, level) }
    end

    def self.set_root_level(level : Level) : Nil
      set_level(LoggerConfig::ROOT_NAME, level)
    end

    def self.shutdown : Nil
      LogManager.shutdown
    end
  end
end
