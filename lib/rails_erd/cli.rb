# frozen_string_literal: true

require "rails_erd"
require "choice"

Choice.options do
  separator ""
  separator "Diagram options:"

  option :generator do
    long "--generator=Generator"
    desc "Generator to use (mermaid, graphviz, or tbls). Defaults to mermaid."
  end

  option :mermaid_style do
    long "--mermaid_style=STYLE"
    desc "Mermaid diagram style: classdiagram (default) or erdiagram. Only applies when generator is mermaid."
  end

  option :title do
    long "--title=TITLE"
    desc "Replace default diagram title with a custom one."
  end

  option :notation do
    long "--notation=STYLE"
    desc "Diagram notation style, one of simple, bachman, uml or crowsfoot (avaiable only with Graphviz engine)."
  end

  option :attributes do
    long "--attributes=TYPE,..."
    desc "Attribute groups to display: false, content, primary_keys, foreign_keys, timestamps and/or inheritance."
  end

  option :orientation do
    long "--orientation=ORIENTATION"
    desc "Orientation of diagram, either horizontal (default) or vertical."
  end

  option :inheritance do
    long "--inheritance"
    desc "Display (single table) inheritance relationships."
  end

  option :polymorphism do
    long "--polymorphism"
    desc "Display polymorphic and abstract entities."
  end

  option :no_recursive do
    long "--no-recursive"
    desc "Omit self-referential relationships (an entity related to itself)."
  end

  option :no_indirect do
    long "--direct"
    desc "Omit indirect relationships (through other entities)."
  end

  option :no_disconnected do
    long "--connected"
    desc "Omit entities without relationships."
  end

  option :only do
    long "--only"
    desc "Filter to only include listed models in diagram."
  end

  option :only_recursion_depth do
    long "--only_recursion_depth=INTEGER"
    desc "Recurses into relations specified by --only upto a depth N."
  end

  option :exclude do
    long "--exclude"
    desc "Filter to exclude listed models in diagram."
  end

  option :only_attributes do
    long "--only_attributes=MODEL.ATTRIBUTE,..."
    desc "Show only the listed attributes for a model, e.g. Book.title,Book.isbn. Models that are not listed keep all their attributes."
  end

  option :exclude_attributes do
    long "--exclude_attributes=MODEL[.ATTRIBUTE],..."
    desc "Hide attributes per model. Use Model to hide all its attributes or Model.attribute to hide one, e.g. BigTable,User.password_digest."
  end

  option :sort do
    long "--sort=BOOLEAN"
    desc "Sort attribute list alphabetically"
  end

  option :prepend_primary do
    long "--prepend_primary=BOOLEAN"
    desc "Ensure primary key is at start of attribute list"
  end

  option :cluster do
    long "--cluster"
    desc "Display models in subgraphs based on their namespace."
  end

  option :splines do
    long "--splines=SPLINE_TYPE"
    desc "Control how edges are represented. See http://www.graphviz.org/doc/info/attrs.html#d:splines for values."
  end

  option :table_names do
    long "--table_names=BOOLEAN"
    desc "Label each entity with the table name instead of the ActiveRecord class name."
  end

  option :native_types do
    long "--native_types=BOOLEAN"
    desc "Display the db-native types instead of the Rails migration ones."
  end

  separator ""
  separator "Output options:"

  option :filename do
    long "--filename=FILENAME"
    desc "Basename of the output diagram."
  end

  option :filetype do
    long "--filetype=TYPE"
    desc "Output file type. Available types depend on the diagram renderer."
  end

  option :no_markup do
    long "--no-markup"
    desc "Disable markup for enhanced compatibility of .dot output with other applications."
  end

  option :open do
    long "--open"
    desc "Open the output file after it has been saved."
  end

  separator ""
  separator "Common options:"

  option :help do
    long "--help"
    desc "Display this help message."
  end

  option :debug do
    long "--debug"
    desc "Show stack traces when an error occurs."
  end

  option :version do
    short "-v"
    long "--version"
    desc "Show version and quit."
    action do
      require "rails_erd/version"
      $stderr.puts RailsERD::BANNER
      exit
    end
  end

  option :config_file do
    short "-c"
    long "--config=FILENAME"
    desc "Configuration file to use"
  end
end

module RailsERD
  class CLI
    attr_reader :path, :options

    # Options that should be converted to symbols
    SYMBOL_OPTIONS = %i[generator mermaid_style filetype notation orientation].freeze

    # Options that should be converted to booleans
    BOOLEAN_OPTIONS = %i[sort prepend_primary table_names native_types].freeze

    class << self
      def start
        path = Choice.rest.first || Dir.pwd
        options = Choice.choices.each_with_object({}) do |(key, value), opts|
          key_sym = key.to_sym
          if key.start_with? "no_"
            opts[key.gsub("no_", "").to_sym] = !value
          elsif value.to_s.include? ","
            opts[key_sym] = value.split(",").map(&:to_s)
          elsif SYMBOL_OPTIONS.include?(key_sym) && value.is_a?(String)
            opts[key_sym] = value.to_sym
          elsif BOOLEAN_OPTIONS.include?(key_sym)
            opts[key_sym] = !%w[false no].include?(value)
          else
            opts[key_sym] = value
          end
        end
        if options[:config_file] && options[:config_file] != ''
          RailsERD.options = RailsERD.default_options.merge(Config.load(options[:config_file]))
        end
        new(path, options).start
      end
    end

    def initialize(path, options)
      @path, @options = path, options
      generator = options[:generator] || RailsERD.options[:generator]
      case generator
      when :mermaid  then require "rails_erd/diagram/mermaid"
      when :tbls     then require "rails_erd/diagram/tbls"
      when :graphviz then require "rails_erd/diagram/graphviz"
      else                require "rails_erd/diagram/mermaid"
      end
    end

    def start
      load_application
      create_diagram
    rescue Exception => e
      $stderr.puts "Failed: #{e.class}: #{e.message}"
      $stderr.puts e.backtrace.map { |t| "    from #{t}" } if options[:debug]
    end

    private

    def load_application
      $stderr.puts "Loading application in '#{File.basename(path)}'..."
      environment_path = "#{path}/config/environment.rb"
      require environment_path

      if defined? Rails
        Rails.application.eager_load!
        Rails.application.config.eager_load_namespaces.each(&:eager_load!) if Rails.application.config.respond_to?(:eager_load_namespaces)
      end
    rescue ::LoadError
      error_message = <<~EOS
        Tried to load your application environment from '#{environment_path}' but the file was not present.
        This means that your models might not get loaded fully when the diagram gets built. This can
        make your entity diagram incomplete.

        However, if you are using ActiveRecord without Rails just make sure your models get
        loaded eagerly before we generate the ERD (for example, explicitly require your application
        bootstrap file before calling rails-erd from your Rakefile). We will continue without loading the environment file,
        and recommend you check your diagram for missing models after it gets generated.
      EOS
      puts error_message
    rescue TypeError
    end

    def generator
      generator_type = options[:generator] || RailsERD.options[:generator]
      case generator_type
      when :mermaid  then RailsERD::Diagram::Mermaid
      when :tbls     then RailsERD::Diagram::Tbls
      when :graphviz then RailsERD::Diagram::Graphviz
      else                RailsERD::Diagram::Mermaid
      end
    end

    def create_diagram
      $stderr.puts "Generating entity-relationship diagram for #{ActiveRecord::Base.descendants.length} models..."
      file = generator.create(options)
      $stderr.puts "Diagram saved to '#{file}'."
      `open #{file}` if options[:open]
    end
  end
end
