package careloop.relay.feed;

import java.time.Instant;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/**
 * Holds the latest cleaned notices in memory, sorted by last updated date then NID, which is the
 * order pages are served in. A failed refresh keeps the previous data.
 */
@Component
public class NoticeStore {

    private static final Logger log = LoggerFactory.getLogger(NoticeStore.class);
    static final Comparator<Notice> ORDER =
            Comparator.comparing(Notice::lastUpdated).thenComparing(Notice::nid);

    public record Snapshot(List<Notice> notices, Instant loadedAt, int recordsRead, int rejected) {}

    private final FeedLoader loader;
    private final AtomicReference<Snapshot> current = new AtomicReference<>();

    public NoticeStore(FeedLoader loader) {
        this.loader = loader;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void loadOnStartup() {
        refresh();
    }

    @Scheduled(fixedDelayString = "${relay.feed.refresh-interval:PT6H}", initialDelayString = "${relay.feed.refresh-interval:PT6H}")
    public void refresh() {
        long started = System.nanoTime();
        try {
            FeedLoader.LoadResult result = loader.load();
            List<Notice> sorted = result.notices().stream().sorted(ORDER).toList();
            current.set(new Snapshot(sorted, Instant.now(), result.recordsRead(), result.rejected()));
            log.info("Feed loaded: read={} kept={} rejected={} ms={}",
                    result.recordsRead(), sorted.size(), result.rejected(), (System.nanoTime() - started) / 1_000_000);
        } catch (Exception e) {
            if (e instanceof InterruptedException) {
                Thread.currentThread().interrupt();
            }
            log.warn("Feed refresh failed, keeping previous data: {}", e.toString());
        }
    }

    public Snapshot snapshot() {
        return current.get();
    }

    /** Notices updated on or after {@code since}, after the cursor position, at most {@code limit}. */
    public List<Notice> page(LocalDate since, Cursor after, int limit) {
        Snapshot s = current.get();
        if (s == null) {
            return List.of();
        }
        return s.notices().stream()
                .filter(n -> since == null || !n.lastUpdated().isBefore(since))
                .filter(n -> after == null || after.isBefore(n))
                .limit(limit)
                .toList();
    }
}
