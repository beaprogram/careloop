package careloop.relay.feed;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/** One record exactly as the feed sends it. Every field is untrusted text. */
@JsonIgnoreProperties(ignoreUnknown = true)
public record RawNotice(
        @JsonProperty("NID") String nid,
        @JsonProperty("Title") String title,
        @JsonProperty("URL") String url,
        @JsonProperty("Organization") String organization,
        @JsonProperty("Product") String product,
        @JsonProperty("Issue") String issue,
        @JsonProperty("Category") String category,
        @JsonProperty("Recall class") String recallClass,
        @JsonProperty("Last updated") String lastUpdated,
        @JsonProperty("Archived") String archived) {}
