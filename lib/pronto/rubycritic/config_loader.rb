# frozen_string_literal: true

require 'yaml'
require 'pronto/config_file'

module Pronto
  class RubyCritic < Runner
    module ConfigLoader
      module_function

      # Top-level keys that SmellFilter expects to be sub-mappings. A non-Hash
      # value here (e.g. `reek: false`, `complexity: 10`) is a user typo; we
      # drop it with a warning rather than letting it crash SmellFilter#dig.
      RECOGNISED_SECTIONS = %w[reek flay flog complexity churn].freeze

      def load_runner_config(filename, cwd: Dir.pwd)
        path = File.join(cwd, filename)
        return {} unless File.exist?(path)

        # aliases are deliberately NOT permitted: YAML anchors/aliases are not
        # used by this gem's config schema, and enabling them exposes a
        # billion-laughs expansion DoS on a config file that, in CI, can be
        # supplied by an untrusted pull request.
        parsed = YAML.safe_load_file(path, permitted_classes: [Symbol])
        return {} if parsed.nil?
        return validate_sections(parsed, filename) if parsed.is_a?(Hash)

        # YAML like ":\n:\n- [" parses to a Symbol / Array / scalar — not a
        # Hash. SmellFilter expects a Hash (calls #dig). Reject anything else.
        warn("pronto-rubycritic: #{filename} must be a YAML mapping (Hash); " \
             "got #{parsed.class}. Ignoring.")
        {}
      rescue Psych::Exception => e
        # Covers SyntaxError, DisallowedClass, and AliasesNotEnabled (the last
        # one fires when a config uses a YAML alias, which we intentionally
        # disable above).
        warn("pronto-rubycritic: invalid YAML in #{filename}: #{e.class}: #{e.message}")
        {}
      end

      def validate_sections(config, filename)
        config.each_with_object({}) do |(key, value), acc|
          if RECOGNISED_SECTIONS.include?(key) && !value.is_a?(Hash)
            warn("pronto-rubycritic: #{filename}: section '#{key}' must be a mapping " \
                 "(got #{value.class}); ignoring it.")
            next
          end

          acc[key] = value
        end
      end

      def load_pronto_config
        Pronto::ConfigFile.new.to_h
      rescue StandardError => e
        warn("pronto-rubycritic: could not load .pronto.yml: #{e.class}: #{e.message}")
        {}
      end

      def resolve_severity(env_value:, pronto_config:, valid_levels:, default:)
        raw = first_non_blank(env_value, pronto_severity(pronto_config))
        return default if raw.nil?

        sym = raw.to_s.strip.downcase.to_sym
        return sym if valid_levels.include?(sym)

        warn("pronto-rubycritic: invalid severity #{raw.inspect}, falling back to #{default}.")
        default
      end

      # Reads severity_level from .pronto.yml's `rubycritic:` section without
      # assuming the section is a Hash — a non-Hash section (e.g. `rubycritic: x`)
      # would otherwise raise TypeError from Hash#dig and be swallowed upstream.
      def pronto_severity(pronto_config)
        section = pronto_config['rubycritic'] if pronto_config.is_a?(Hash)
        section.is_a?(Hash) ? section['severity_level'] : nil
      end

      def first_non_blank(*values)
        values.find { |v| !v.nil? && !v.to_s.strip.empty? }
      end
    end
  end
end
