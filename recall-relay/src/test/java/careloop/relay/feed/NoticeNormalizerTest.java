package careloop.relay.feed;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.LocalDate;
import org.junit.jupiter.api.Test;

class NoticeNormalizerTest {

    private static RawNotice raw(String nid, String title, String url, String org, String updated) {
        return new RawNotice(nid, title, url, org, title, "Performance", "Physical medicine", "Type II", updated, "0");
    }

    @Test
    void keepsOnlyTheConfiguredOrganization() {
        assertThat(NoticeNormalizer.normalize(raw("1", "x", null, "TC", "2026-01-01"), "Medical devices")).isEmpty();
        assertThat(NoticeNormalizer.normalize(raw("1", "x", null, " medical devices ", "2026-01-01"), "Medical devices")).isPresent();
    }

    @Test
    void cleansWhitespaceAndBrokenEntities() {
        Notice n = NoticeNormalizer.normalize(
                        raw("44604", "  Concerto & AMP; Basic   Shower Trolley (2019-08-08) ", null, "Medical devices", "2019-08-23"),
                        "Medical devices")
                .orElseThrow();
        assertThat(n.title()).isEqualTo("Concerto & Basic Shower Trolley (2019-08-08)");
        assertThat(NoticeNormalizer.clean("a &amp; b &quot;c&quot; &lt;d&gt;")).isEqualTo("a & b \"c\" <d>");
        assertThat(NoticeNormalizer.clean("bad\u0000char")).isEqualTo("bad char");
        assertThat(NoticeNormalizer.clean("   ")).isNull();
    }

    @Test
    void htmlInTextStaysAsPlainText() {
        Notice n = NoticeNormalizer.normalize(
                        raw("9", "<script>alert(1)</script>", null, "Medical devices", "2026-01-01"), "Medical devices")
                .orElseThrow();
        assertThat(n.title()).isEqualTo("<script>alert(1)</script>");
    }

    @Test
    void onlyOfficialHttpsLinksAreKept() {
        assertThat(NoticeNormalizer.officialUrl("https://recalls-rappels.canada.ca/en/alert-recall/x")).isNotNull();
        assertThat(NoticeNormalizer.officialUrl("http://recalls-rappels.canada.ca/en/x")).isNull();
        assertThat(NoticeNormalizer.officialUrl("https://evil.example/https://recalls-rappels.canada.ca/")).isNull();
        assertThat(NoticeNormalizer.officialUrl("javascript:alert(1)")).isNull();
    }

    @Test
    void rejectsBadIdsAndDates() {
        assertThat(NoticeNormalizer.normalize(raw("1; DROP", "x", null, "Medical devices", "2026-01-01"), "Medical devices")).isEmpty();
        assertThat(NoticeNormalizer.normalize(raw("1", "x", null, "Medical devices", "17/12/2026"), "Medical devices")).isEmpty();
        assertThat(NoticeNormalizer.normalize(raw("1", "x", null, "Medical devices", "2026-12-17"), "Medical devices").orElseThrow().lastUpdated())
                .isEqualTo(LocalDate.of(2026, 12, 17));
    }

    @Test
    void capsLongText() {
        assertThat(NoticeNormalizer.clean("a".repeat(400))).hasSize(NoticeNormalizer.MAX_TEXT);
    }
}
