package careloop.relay.feed;

import java.time.LocalDate;

/** A cleaned medical device notice, the shape Salesforce receives. Text is plain, not HTML. */
public record Notice(
        String nid,
        String title,
        String product,
        String issue,
        String category,
        String recallClass,
        String url,
        LocalDate lastUpdated,
        boolean archived) {}
