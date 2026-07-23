# frozen_string_literal: true

require 'pathname'

module Pronto
  class RubyCritic < Runner
    # Applies user-provided filters from .rubycritic-pronto.yml to the list of
    # analysed modules. Only implements filters that map to real RubyCritic
    # attributes. See CHANGELOG for features dropped in 0.12.0 (reek.min_severity).
    #
    # Every config value is consumed defensively: a malformed section (non-Hash)
    # or a wrong-typed value (non-numeric threshold, scalar `exclude`, junk
    # `max_smells`) is ignored rather than raising. A raise here would be
    # swallowed by the runner's top-level rescue and silently turn the whole
    # quality gate into a false "all clear" — the worst failure mode for a linter.
    class SmellFilter
      SMELL_FILTER_KEYS = %w[flay flog reek].freeze

      def initialize(config)
        @config = config.is_a?(Hash) ? config : {}
      end

      def call(modules)
        # Fast path: an empty/nil config is semantically transparent — never
        # mutate input modules, never call mod.smells=. This lets the filter
        # be chained harmlessly.
        return Array(modules) if @config.empty?

        Array(modules).filter_map { |mod| filter_module(mod) }
      end

      private

      def filter_module(mod)
        return nil unless module_within_thresholds?(mod)

        filtered = filter_smells(Array(mod.smells))
        return nil if filtered.empty? && any_smell_filter?

        mod.smells = filtered if mod.respond_to?(:smells=)
        mod
      end

      def filter_smells(smells)
        smells = by_analyser_exclude(smells, 'flay')
        smells = by_analyser_exclude(smells, 'flog')
        smells = by_analyser_max_score(smells, 'flay')
        smells = by_analyser_max_score(smells, 'flog')
        smells = by_reek_smell_types(smells)
        limited(smells)
      end

      def module_within_thresholds?(mod)
        return false if above_threshold?('complexity', mod, :complexity)
        return false if above_threshold?('churn',      mod, :churn)

        true
      end

      def above_threshold?(name, mod, attr)
        # Float(_, exception: false) returns nil for non-numeric config (e.g.
        # `complexity.max: high`), so a bad value disables the filter instead of
        # silently coercing to 0.0 (which would drop every module) or raising.
        max = Float(section(name)['max'], exception: false)
        return false if max.nil?
        return false unless mod.respond_to?(attr)

        value = mod.public_send(attr)
        return false unless value.respond_to?(:to_f)

        value.to_f > max
      end

      def by_analyser_max_score(smells, analyser)
        max = Float(section(analyser)['max_score'], exception: false)
        return smells if max.nil?

        smells.reject do |s|
          smell_from_analyser?(s, analyser) &&
            s.respond_to?(:score) && s.score.to_f > max
        end
      end

      def by_analyser_exclude(smells, analyser)
        # Normalise to non-empty glob strings so a scalar (`exclude: '*.rb'`) or
        # a list with non-string entries never reaches String#any? / fnmatch.
        patterns = Array(section(analyser)['exclude']).map(&:to_s).reject(&:empty?)
        return smells if patterns.empty?

        smells.reject do |s|
          smell_from_analyser?(s, analyser) && matches_any_pattern?(s, patterns)
        end
      end

      def by_reek_smell_types(smells)
        allowed = Array(section('reek')['smell_types']).map(&:to_s).reject(&:empty?)
        return smells if allowed.empty?

        smells.select do |s|
          next true unless smell_from_analyser?(s, 'reek')

          allowed.include?(s.type.to_s)
        end
      end

      def limited(smells)
        max = section('reek')['max_smells']
        return smells if max.nil?

        count = Integer(max, exception: false)
        return smells if count.nil? || count.negative?

        smells.first(count)
      end

      # Returns the named config section only when it is a Hash; a scalar/array/
      # bool value (a plausible YAML typo like `reek: false` or `complexity: 10`)
      # is treated as "no config for that section" so Hash#dig never raises.
      def section(name)
        value = @config[name]
        value.is_a?(Hash) ? value : {}
      end

      def smell_from_analyser?(smell, analyser)
        smell.respond_to?(:analyser) && smell.analyser.to_s == analyser
      end

      def matches_any_pattern?(smell, patterns)
        location = Array(smell.locations).first
        return false unless location.respond_to?(:pathname)

        relative = to_relative(location.pathname.to_s)
        patterns.any? do |pattern|
          File.fnmatch(pattern, relative, File::FNM_PATHNAME | File::FNM_DOTMATCH)
        end
      end

      def to_relative(path)
        pn = Pathname.new(path)
        return path unless pn.absolute?

        pn.relative_path_from(Pathname.pwd).to_s
      rescue ArgumentError
        path
      end

      def any_smell_filter?
        SMELL_FILTER_KEYS.any? { |k| !section(k).empty? }
      end
    end
  end
end
