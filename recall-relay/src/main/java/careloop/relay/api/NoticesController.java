package careloop.relay.api;

import careloop.relay.RelayProperties;
import careloop.relay.feed.Cursor;
import careloop.relay.feed.Notice;
import careloop.relay.feed.NoticeStore;
import java.time.Instant;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * GET /api/v1/notices?since=YYYY-MM-DD&cursor=...&limit=50
 * Returns medical device notices updated on or after "since", oldest first, in small pages.
 */
@RestController
public class NoticesController {

    public record NoticePage(List<Notice> items, String nextCursor, boolean hasMore, Instant feedLoadedAt) {}

    private final NoticeStore store;
    private final RelayProperties props;

    public NoticesController(NoticeStore store, RelayProperties props) {
        this.store = store;
        this.props = props;
    }

    @GetMapping("/api/v1/notices")
    public ResponseEntity<?> notices(
            @RequestParam(required = false) String since,
            @RequestParam(required = false) String cursor,
            @RequestParam(required = false) Integer limit) {
        NoticeStore.Snapshot snapshot = store.snapshot();
        if (snapshot == null) {
            return error(HttpStatus.SERVICE_UNAVAILABLE, "FEED_UNAVAILABLE", "The relay has not loaded the feed yet.");
        }
        int size = limit == null ? props.paging().defaultLimit() : limit;
        if (size < 1 || size > props.paging().maxLimit()) {
            return error(HttpStatus.BAD_REQUEST, "BAD_LIMIT", "limit must be between 1 and " + props.paging().maxLimit() + ".");
        }
        LocalDate sinceDate;
        Cursor after;
        try {
            sinceDate = since == null || since.isBlank() ? null : LocalDate.parse(since);
            after = cursor == null || cursor.isBlank() ? null : Cursor.decode(cursor);
        } catch (DateTimeParseException | IllegalArgumentException e) {
            return error(HttpStatus.BAD_REQUEST, "BAD_PARAMETER", "since must be YYYY-MM-DD and cursor must come from a previous page.");
        }
        List<Notice> page = store.page(sinceDate, after, size + 1);
        boolean hasMore = page.size() > size;
        List<Notice> items = hasMore ? page.subList(0, size) : page;
        String next = hasMore ? Cursor.of(items.get(items.size() - 1)).encode() : null;
        return ResponseEntity.ok(new NoticePage(items, next, hasMore, snapshot.loadedAt()));
    }

    static ResponseEntity<Map<String, String>> error(HttpStatus status, String code, String message) {
        return ResponseEntity.status(status).body(Map.of("errorCode", code, "message", message));
    }
}
