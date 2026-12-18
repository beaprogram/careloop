package careloop.relay.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import careloop.relay.feed.NoticeStore;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class NoticesApiTest {

    private static final String KEY = "test-key-not-secret";

    @Autowired
    MockMvc mvc;

    @Autowired
    NoticeStore store;

    private final JsonMapper json = JsonMapper.builder().build();

    @Test
    void storeKeepsOnlyMedicalDevicesFromFixture() {
        NoticeStore.Snapshot s = store.snapshot();
        assertThat(s.recordsRead()).isEqualTo(19);
        assertThat(s.notices()).hasSize(15);
        assertThat(s.rejected()).isZero();
    }

    @Test
    void requiresApiKey() throws Exception {
        mvc.perform(get("/api/v1/notices")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, "wrong")).andExpect(status().isUnauthorized());
    }

    @Test
    void healthIsOpen() throws Exception {
        mvc.perform(get("/actuator/health")).andExpect(status().isOk());
    }

    @Test
    void pagesThroughEveryNoticeExactlyOnceInOrder() throws Exception {
        List<String> seen = new ArrayList<>();
        String cursor = null;
        int pages = 0;
        do {
            var request = get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("limit", "4");
            if (cursor != null) {
                request = request.param("cursor", cursor);
            }
            MvcResult result = mvc.perform(request).andExpect(status().isOk()).andReturn();
            JsonNode body = json.readTree(result.getResponse().getContentAsString());
            body.get("items").forEach(item -> seen.add(item.get("lastUpdated").asString() + "|" + item.get("nid").asString()));
            cursor = body.get("hasMore").asBoolean() ? body.get("nextCursor").asString() : null;
            pages++;
        } while (cursor != null);
        assertThat(pages).isEqualTo(4);
        assertThat(seen).hasSize(15).doesNotHaveDuplicates().isSorted();
    }

    @Test
    void sinceFiltersByLastUpdated() throws Exception {
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("since", "2026-10-01").param("limit", "50"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items.length()").value(4))
                .andExpect(jsonPath("$.items[0].nid").value("82696"))
                .andExpect(jsonPath("$.hasMore").value(false));
    }

    @Test
    void returnsCleanTextAndOfficialLinks() throws Exception {
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("since", "2019-08-23").param("limit", "1"))
                .andExpect(jsonPath("$.items[0].nid").value("44604"))
                .andExpect(jsonPath("$.items[0].title").value("Concerto & Basic Shower Trolley (2019-08-08)"))
                .andExpect(jsonPath("$.items[0].url").value(org.hamcrest.Matchers.startsWith("https://recalls-rappels.canada.ca/")));
    }

    @Test
    void rejectsBadParameters() throws Exception {
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("limit", "0")).andExpect(status().isBadRequest());
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("limit", "201")).andExpect(status().isBadRequest());
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("since", "yesterday"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errorCode").value("BAD_PARAMETER"));
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).param("cursor", "not-a-cursor")).andExpect(status().isBadRequest());
    }

    @Test
    void echoesSafeCorrelationIds() throws Exception {
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).header(CorrelationFilter.HEADER, "abc-123"))
                .andExpect(header().string(CorrelationFilter.HEADER, "abc-123"));
        MvcResult r = mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).header(CorrelationFilter.HEADER, "bad id\r\nx"))
                .andReturn();
        assertThat(r.getResponse().getHeader(CorrelationFilter.HEADER)).matches("[0-9a-f-]{36}");
    }

    @Test
    void simulatesFailuresForDrills() throws Exception {
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).header(SimulationFilter.HEADER, "429"))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().string("Retry-After", "7"));
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).header(SimulationFilter.HEADER, "500"))
                .andExpect(status().isInternalServerError());
        mvc.perform(get("/api/v1/notices").header(ApiKeyFilter.HEADER, KEY).header(SimulationFilter.HEADER, "timeout"))
                .andExpect(status().isGatewayTimeout());
        mvc.perform(get("/api/v1/notices").header(SimulationFilter.HEADER, "500")).andExpect(status().isUnauthorized());
    }
}
