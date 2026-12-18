package careloop.relay.feed;

import careloop.relay.RelayProperties;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.ArrayList;
import java.util.List;
import org.springframework.core.io.ResourceLoader;
import org.springframework.stereotype.Component;
import tools.jackson.core.JsonParser;
import tools.jackson.core.JsonToken;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.json.JsonMapper;

/**
 * Reads the feed from an https URL, a file or the classpath, one record at a time with the
 * streaming parser, so the whole 16 MB document is never held as a tree.
 */
@Component
public class FeedLoader {

    public record LoadResult(List<Notice> notices, int recordsRead, int rejected) {}

    private final RelayProperties props;
    private final ResourceLoader resources;
    // Jackson 3 fails on trailing tokens by default; streaming one array element at a time needs it off.
    private final JsonMapper mapper =
            JsonMapper.builder().disable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).build();

    public FeedLoader(RelayProperties props, ResourceLoader resources) {
        this.props = props;
        this.resources = resources;
    }

    public LoadResult load() throws IOException, InterruptedException {
        String location = props.feed().location();
        if (location.startsWith("https://") || location.startsWith("http://")) {
            HttpClient client = HttpClient.newBuilder()
                    .connectTimeout(props.feed().connectTimeout())
                    .followRedirects(HttpClient.Redirect.NORMAL)
                    .build();
            HttpRequest request = HttpRequest.newBuilder(URI.create(location))
                    .timeout(props.feed().readTimeout())
                    .header("Accept", "application/json")
                    .GET()
                    .build();
            HttpResponse<InputStream> response = client.send(request, HttpResponse.BodyHandlers.ofInputStream());
            if (response.statusCode() != 200) {
                response.body().close();
                throw new IOException("Feed returned HTTP " + response.statusCode());
            }
            try (InputStream in = response.body()) {
                return parse(in);
            }
        }
        try (InputStream in = resources.getResource(location).getInputStream()) {
            return parse(in);
        }
    }

    LoadResult parse(InputStream in) throws IOException {
        List<Notice> kept = new ArrayList<>();
        int read = 0;
        int rejected = 0;
        try (JsonParser parser = mapper.createParser(in)) {
            if (parser.nextToken() != JsonToken.START_ARRAY) {
                throw new IOException("Feed is not a JSON array");
            }
            while (parser.nextToken() == JsonToken.START_OBJECT) {
                RawNotice raw = mapper.readValue(parser, RawNotice.class);
                read++;
                var notice = NoticeNormalizer.normalize(raw, props.feed().keepOrganization());
                if (notice.isPresent()) {
                    kept.add(notice.get());
                } else if (raw.organization() != null
                        && raw.organization().trim().equalsIgnoreCase(props.feed().keepOrganization())) {
                    rejected++;
                }
            }
        }
        return new LoadResult(kept, read, rejected);
    }
}
