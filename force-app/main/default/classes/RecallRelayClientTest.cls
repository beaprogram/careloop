@IsTest
private class RecallRelayClientTest {
  private static RecallRelayClient.RelayException expectError(String step) {
    RecallRelayMock.install(new List<String>{ step });
    try {
      RecallRelayClient.fetchChanges(
        Date.newInstance(2026, 10, 1),
        null,
        50,
        'corr-1'
      );
      Assert.fail('Expected a RelayException for ' + step);
    } catch (RecallRelayClient.RelayException e) {
      return e;
    }
    return null;
  }

  @IsTest
  static void parsesTheRealRelayPage() {
    RecallRelayMock mock = RecallRelayMock.install(new List<String>{ 'ok' });
    Test.startTest();
    RecallRelayClient.NoticePage page = RecallRelayClient.fetchChanges(
      Date.newInstance(2026, 10, 1),
      'abc+/=',
      5,
      'corr-123'
    );
    Test.stopTest();
    Assert.areEqual(5, page.items.size());
    Assert.isTrue(page.hasMore);
    Assert.isNotNull(page.nextCursor);
    Assert.isTrue(
      page.items[0].url.startsWith('https://recalls-rappels.canada.ca/')
    );
    HttpRequest req = mock.requests[0];
    Assert.isTrue(
      req.getEndpoint()
        .startsWith('callout:Recall_Relay/api/v1/notices?limit=5'),
      req.getEndpoint()
    );
    Assert.isTrue(
      req.getEndpoint().contains('since=2026-10-01'),
      req.getEndpoint()
    );
    Assert.isTrue(
      req.getEndpoint().contains('cursor=abc%2B%2F%3D'),
      'Cursor is URL encoded: ' + req.getEndpoint()
    );
    Assert.areEqual('corr-123', req.getHeader('X-Correlation-Id'));
    Assert.areEqual('GET', req.getMethod());
    Assert.isNull(
      req.getHeader('X-Api-Key'),
      'The API key comes from the External Credential, not Apex'
    );
  }

  @IsTest
  static void mapsFailuresToCategories() {
    RecallRelayClient.RelayException e = expectError('429');
    Assert.areEqual('Rate Limited', e.errorCategory);
    Assert.areEqual(30, e.retryAfterSeconds);
    Assert.areEqual('Server Error', expectError('500').errorCategory);
    Assert.areEqual('Server Error', expectError('503').errorCategory);
    Assert.areEqual('Configuration', expectError('401').errorCategory);
    Assert.areEqual('Client Error', expectError('400').errorCategory);
    Assert.areEqual('Parse Error', expectError('badjson').errorCategory);
    RecallRelayClient.RelayException timeout = expectError('timeout');
    Assert.areEqual('Timeout', timeout.errorCategory);
    Assert.isNull(timeout.httpStatus);
  }

  @IsTest
  static void pageWithoutItemsIsAParseError() {
    Assert.areEqual(
      'Parse Error',
      expectError('page:{"hasMore":false}').errorCategory
    );
  }

  @IsTest
  static void calloutFailuresAreClassified() {
    // Real message seen in careloop-dev before the API key was entered (docs/runbook.md RB-007).
    Assert.areEqual(
      'Configuration',
      RecallRelayClient.calloutCategory(
        'Field Recall_Relay_Auth.ApiKey does not exist. Check spelling.'
      )
    );
    Assert.areEqual(
      'Configuration',
      RecallRelayClient.calloutCategory(
        'java.net.UnknownHostException: recall-relay.invalid'
      )
    );
    Assert.areEqual(
      'Timeout',
      RecallRelayClient.calloutCategory('Read timed out')
    );
    Assert.areEqual(
      'Server Error',
      RecallRelayClient.calloutCategory('Connection reset')
    );
    Assert.areEqual('Server Error', RecallRelayClient.calloutCategory(null));
  }

  @IsTest
  static void missingCredentialIsAConfigurationError() {
    RecallRelayClient.RelayException e = expectError('nocredential');
    Assert.areEqual('Configuration', e.errorCategory);
  }
}
