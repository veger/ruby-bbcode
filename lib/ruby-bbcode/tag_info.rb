module RubyBBCode
  # TagInfo is basically what the regex scan get's converted into during the TagSifter#process_text method.
  # This class was made mostly just to keep track of all of the confusing the logic conditions that are checked.
  #
  class TagInfo
    REGEX_STRING = '(?:(\[ (\/)? (\* | (?:\w+)) ((?:=[^\[\]]+) | (?:\s\w+=\w+)* | (?:[^\]]*))? \] (\s*)) | ([^\[]+))'.gsub(' ', '').freeze
    REGEX = /#{REGEX_STRING}/i.freeze

    COMPLETE_MATCH = 0
    CLOSING_MATCH = 1
    TAG_MATCH = 2
    TAG_PARAM_MATCH = 3
    WHITESPACE_AFTER_TAG = 4
    TEXT = 5

    def initialize(tag_info, dictionary)
      @tag_data = find_tag_info(tag_info, dictionary)
    end

    def [](key)
      @tag_data[key]
    end

    def []=(key, value)
      @tag_data[key] = value
    end

    # Definition of this instance (when it represents a tag element)
    attr_reader :definition

    # Returns the text (when this instance represents a text element)
    def text
      @tag_data[:text]
    end

    # Returns the whitespace that was available directly after the tag definition
    def whitespace
      @tag_data[:whitespace]
    end

    # Returns the type of the cuvvrent tag/node, which is either :opening_tag, :closing_tag, or :text
    def type
      return :opening_tag if element_is_opening_tag?
      return :text if element_is_text?
      return :closing_tag if element_is_closing_tag?
    end

    # Converts this instance (from a tag) into a text element
    def handle_tag_as_text
      self[:is_tag] = false
      self[:closing_tag] = false
      self[:text] = self[:complete_match]
    end

    # Returns true if this instance represents a tag element
    def element_is_tag?
      self[:is_tag]
    end

    # Returns true if this instance represents a text element
    def element_is_text?
      !self[:is_tag]
    end

    # Returns true if this instance represents an opening tag element
    def element_is_opening_tag?
      self[:is_tag] && !self[:closing_tag]
    end

    # Returns true if this instance represents a closing tag element
    def element_is_closing_tag?
      self[:is_tag] &&  self[:closing_tag]
    end

    # Returns true if this tag element is included in the set of available tags
    def tag_in_dictionary?
      !@definition.nil?
    end

    # Returns true if the tag that is represented by this instance is restricted on where it is allowed, i.e. if it is restricted by certain parent tags.
    def only_allowed_in_parent_tags?
      !@definition[:only_in].nil?
    end

    # Returns true if the tag element is allowed in the provided parent_tag
    def allowed_in?(parent_tag)
      !only_allowed_in_parent_tags? || @definition[:only_in].include?(parent_tag)
    end

    # Returns true if this tag has quick parameter support
    def can_have_quick_param?
      @definition[:allow_quick_param]
    end

    # Returns true if the tag param matches the regex pattern defined in tags.rb
    def invalid_quick_param?
      @tag_data.key? :invalid_quick_param
    end

    protected

    # Tags with a single parameter accept it both as quick parameter ([tag=value]) and as named
    # parameter ([tag name=value]). Apply the quick parameter format to the named form as well,
    # so it cannot be used to bypass the format check (e.g. a javascript: URL in [url url='...']).
    def validate_named_param_format!(ti)
      format = @definition[:quick_param_format]
      param_tokens = @definition[:param_tokens]
      return if format.nil? || param_tokens.nil? || param_tokens.length != 1

      token = param_tokens[0][:token]
      value = ti[:params][token]
      return if value.nil?

      value_array = value.scan(format)[0]
      if value_array.nil?
        ti[:invalid_quick_param] = value
      else
        ti[:params][token] = value_array[0]
      end
    end

    # Returns a default info structure used by all tags
    def default_tag_info(tag_info)
      {
        errors: [],
        complete_match: tag_info[COMPLETE_MATCH],
        whitespace: tag_info[WHITESPACE_AFTER_TAG]
      }
    end

    # Convert the result of the TagSifter#process_text regex into a more usable hash, that is used by the rest of the parser.
    # tag_info should a result of the regex of TagSifter#process_text
    # Returns the tag hash
    def find_tag_info(tag_info, dictionary)
      ti = default_tag_info(tag_info)
      ti[:is_tag] = (tag_info[COMPLETE_MATCH]&.start_with? '[')
      if ti[:is_tag]
        ti[:closing_tag] = (tag_info[CLOSING_MATCH] == '/')
        ti[:tag] = tag_info[TAG_MATCH].to_sym.downcase
        ti[:params] = {}
        @definition = dictionary[ti[:tag]]
        if !tag_in_dictionary?
          # Tag is not defined in dictionary, so treat as text
          raise "unknown tag #{ti[:tag]}" if RubyBBCode.configuration.ignore_unknown_tags == :exception

          ti = default_tag_info(tag_info)
          ti[:is_tag] = false
          ti[:text] = if RubyBBCode.configuration.ignore_unknown_tags == :text
                        tag_info[COMPLETE_MATCH]
                      else
                        ''
                      end
        elsif (tag_info[TAG_PARAM_MATCH][0] == '=') && can_have_quick_param?
          quick_param = tag_info[TAG_PARAM_MATCH][1..-1]
          # Get list of parameter values and add them as (regular) parameters
          value_array = quick_param.scan(@definition[:quick_param_format])[0]
          if value_array.nil?
            ti[:invalid_quick_param] = quick_param
          else
            param_tokens = @definition[:param_tokens]
            value_array[0..param_tokens.length - 1].each.with_index do |value, i|
              ti[:params][param_tokens[i][:token]] = value
            end
          end
        elsif tag_info[TAG_PARAM_MATCH][0] == "\s"
          regex_string = '((\w+)=([\w#]+)) | ((\w+)="([^"]+)") | ((\w+)=\'([^\']+)\')'
          tag_info[TAG_PARAM_MATCH].scan(/#{regex_string}/ix) do |param_info|
            param = param_info[1] || param_info[4] || param_info[7]
            value = param_info[2] || param_info[5] || param_info[8]
            ti[:params][param.to_sym] = value
          end
          validate_named_param_format!(ti)
        end
      else
        # Plain text
        ti[:text] = tag_info[TEXT]
      end
      ti
    end
  end
end
