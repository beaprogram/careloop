package careloop.relay.feed;

import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.Locale;
import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Cleans untrusted feed text. Trims and collapses whitespace, decodes the few HTML entities the
 * feed uses (including the broken "&amp; AMP;" form), drops control characters, caps lengths and
 * only keeps links to the official recalls site. Output is plain text: the Salesforce UI escapes
 * it again when it is shown.
 */
public final class NoticeNormalizer {

    public static final String OFFICIAL_PREFIX = "https://recalls-rappels.canada.ca/";
    static final int MAX_TEXT = 255;

    private static final Pattern WHITESPACE = Pattern.compile("\\s+");
    private static final Pattern CONTROL = Pattern.compile("[\\p{Cntrl}&&[^\\t\\n\\r]]");
    private static final Pattern AMP = Pattern.compile("&\\s?amp;", Pattern.CASE_INSENSITIVE);
    private static final Pattern NID = Pattern.compile("^[0-9A-Za-z-]{1,20}$");

    private NoticeNormalizer() {}

    public static Optional<Notice> normalize(RawNotice raw, String keepOrganization) {
        if (raw == null || raw.organization() == null
                || !raw.organization().trim().equalsIgnoreCase(keepOrganization)) {
            return Optional.empty();
        }
        String nid = clean(raw.nid());
        if (nid == null || !NID.matcher(nid).matches()) {
            return Optional.empty();
        }
        LocalDate updated;
        try {
            updated = LocalDate.parse(clean(raw.lastUpdated()));
        } catch (DateTimeParseException | NullPointerException e) {
            return Optional.empty();
        }
        return Optional.of(new Notice(
                nid,
                clean(raw.title()),
                clean(raw.product()),
                clean(raw.issue()),
                clean(raw.category()),
                clean(raw.recallClass()),
                officialUrl(raw.url()),
                updated,
                "1".equals(clean(raw.archived()))));
    }

    static String clean(String value) {
        if (value == null) {
            return null;
        }
        String s = CONTROL.matcher(value).replaceAll(" ");
        s = AMP.matcher(s).replaceAll("&");
        s = s.replace("&quot;", "\"").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">");
        s = WHITESPACE.matcher(s).replaceAll(" ").trim();
        if (s.isEmpty()) {
            return null;
        }
        return s.length() > MAX_TEXT ? s.substring(0, MAX_TEXT) : s;
    }

    static String officialUrl(String value) {
        String s = clean(value);
        if (s == null) {
            return null;
        }
        return s.toLowerCase(Locale.ROOT).startsWith(OFFICIAL_PREFIX) && !s.contains(" ") ? s : null;
    }
}
