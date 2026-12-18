package careloop.relay;

import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Settings under "relay.". The API key comes from the RELAY_API_KEY environment variable and is
 * never logged.
 */
@ConfigurationProperties(prefix = "relay")
public record RelayProperties(String apiKey, Feed feed, Simulate simulate, Paging paging) {

    public record Feed(String location, Duration connectTimeout, Duration readTimeout, String keepOrganization) {}

    /** Test mode for failure drills. Off unless relay.simulate.enabled=true. */
    public record Simulate(boolean enabled, Duration timeoutDelay, int retryAfterSeconds) {}

    public record Paging(int defaultLimit, int maxLimit) {}
}
