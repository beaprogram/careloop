package careloop.relay.api;

import careloop.relay.RelayProperties;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Failure drills. With relay.simulate.enabled=true, the header X-Relay-Simulate makes the API
 * answer with a timeout (slow response), 429 with Retry-After, or 500. Ignored when disabled.
 */
@Component
@Order(2)
public class SimulationFilter extends OncePerRequestFilter {

    public static final String HEADER = "X-Relay-Simulate";
    private final RelayProperties props;

    public SimulationFilter(RelayProperties props) {
        this.props = props;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        return !props.simulate().enabled() || !request.getRequestURI().startsWith("/api/") || request.getHeader(HEADER) == null;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        String mode = request.getHeader(HEADER);
        switch (mode) {
            case "timeout" -> {
                try {
                    Thread.sleep(props.simulate().timeoutDelay().toMillis());
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
                write(response, HttpServletResponse.SC_GATEWAY_TIMEOUT, "SIMULATED_TIMEOUT");
            }
            case "429" -> {
                response.setHeader("Retry-After", String.valueOf(props.simulate().retryAfterSeconds()));
                write(response, 429, "SIMULATED_RATE_LIMIT");
            }
            case "500" -> write(response, HttpServletResponse.SC_INTERNAL_SERVER_ERROR, "SIMULATED_SERVER_ERROR");
            default -> chain.doFilter(request, response);
        }
    }

    private static void write(HttpServletResponse response, int status, String code) throws IOException {
        response.setStatus(status);
        response.setContentType("application/json");
        response.getWriter().write("{\"errorCode\":\"" + code + "\",\"message\":\"Simulated failure for a drill.\"}");
    }
}
