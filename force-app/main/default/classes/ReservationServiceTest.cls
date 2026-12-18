@IsTest
private class ReservationServiceTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    TestDataFactory.createItems(m.Id, 200, 'Available');
    TestDataFactory.createBorrowers(2);
  }

  private static List<Equipment_Item__c> items() {
    return [
      SELECT Id, Asset_Tag__c
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
      ORDER BY Asset_Tag__c
    ];
  }

  private static Id borrowerId() {
    return [SELECT Id FROM Contact WITH SYSTEM_MODE LIMIT 1].Id;
  }

  private static User staff() {
    return TestDataFactory.staffUser();
  }

  @IsTest
  static void reservesAvailableItemAndStampsDates() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    System.runAs(staff()) {
      Test.startTest();
      Id loanId = ReservationService.reserveOne(
        itemId,
        who,
        null,
        'Lightning Console'
      );
      Test.stopTest();
      Loan__c loan = [
        SELECT Status__c, Due_Date__c, Reserved_On__c, Channel__c
        FROM Loan__c
        WHERE Id = :loanId
        WITH SYSTEM_MODE
      ];
      Assert.areEqual('Reserved', loan.Status__c);
      Assert.areEqual(
        Date.today().addDays(LoanPolicySelector.loanLengthDays()),
        loan.Due_Date__c,
        'Due date comes from the policy'
      );
      Assert.isNotNull(
        loan.Reserved_On__c,
        'Trigger stamps the reservation time'
      );
      Assert.areEqual('Lightning Console', loan.Channel__c);
    }
    Assert.areEqual(
      'Reserved',
      [
        SELECT Status__c
        FROM Equipment_Item__c
        WHERE Id = :itemId
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  @IsTest
  static void secondReservationOfSameItemFails() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    System.runAs(staff()) {
      ReservationService.reserveOne(
        itemId,
        who,
        Date.today().addDays(7),
        'API'
      );
      try {
        ReservationService.reserveOne(
          itemId,
          who,
          Date.today().addDays(7),
          'API'
        );
        Assert.fail('Second reservation should throw');
      } catch (ReservationService.ReservationException e) {
        Assert.isTrue(
          e.getMessage().startsWith(ReservationService.ITEM_NOT_AVAILABLE),
          e.getMessage()
        );
      }
    }
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Loan__c
        WHERE Equipment_Item__c = :itemId
        WITH SYSTEM_MODE
      ],
      'Only one loan per item'
    );
  }

  @IsTest
  static void sameItemTwiceInOneRequestOnlyOneWins() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    List<ReservationService.Request> reqs = new List<ReservationService.Request>{
      new ReservationService.Request(itemId, who, null, 'API'),
      new ReservationService.Request(itemId, who, null, 'API')
    };
    List<ReservationService.Result> results;
    System.runAs(staff()) {
      results = ReservationService.reserve(reqs);
    }
    Assert.isTrue(results[0].success);
    Assert.isFalse(results[1].success);
    Assert.areEqual(
      ReservationService.DUPLICATE_IN_REQUEST,
      results[1].errorCode
    );
  }

  @IsTest
  static void reserves200ItemsInOneBulkCall() {
    Id who = borrowerId();
    List<ReservationService.Request> reqs = new List<ReservationService.Request>();
    for (Equipment_Item__c i : items()) {
      reqs.add(
        new ReservationService.Request(
          i.Id,
          who,
          Date.today().addDays(14),
          'Data Load'
        )
      );
    }
    Assert.areEqual(200, reqs.size());
    List<ReservationService.Result> results;
    Integer queriesUsed;
    Integer dmlUsed;
    System.runAs(staff()) {
      Test.startTest();
      results = ReservationService.reserve(reqs);
      queriesUsed = Limits.getQueries();
      dmlUsed = Limits.getDmlStatements();
      Test.stopTest();
    }
    Integer ok = 0;
    for (ReservationService.Result r : results) {
      ok += r.success ? 1 : 0;
    }
    Assert.areEqual(200, ok, 'All 200 reservations succeed');
    Assert.areEqual(200, [SELECT COUNT() FROM Loan__c WITH SYSTEM_MODE]);
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Equipment_Item__c
        WHERE Status__c = 'Available'
        WITH SYSTEM_MODE
      ]
    );
    Assert.isTrue(
      queriesUsed <= 2,
      'One locking query, no SOQL in loops. Used: ' + queriesUsed
    );
    // Database.setSavepoint counts as one DML statement, plus one insert and one update.
    Assert.areEqual(
      3,
      dmlUsed,
      'Savepoint, one insert and one update for 200 records'
    );
  }

  @IsTest
  static void unavailableAndMissingInputs() {
    User staffUser = staff();
    List<Equipment_Item__c> all = items();
    Equipment_Item__c onHold = new Equipment_Item__c(
      Id = all[1].Id,
      Status__c = 'Safety Hold',
      Hold_Reason__c = 'Test hold'
    );
    update as system onHold;
    Id who = borrowerId();
    List<ReservationService.Result> results;
    System.runAs(staffUser) {
      results = ReservationService.reserve(
        new List<ReservationService.Request>{
          new ReservationService.Request(null, who, null, 'API'),
          new ReservationService.Request(all[1].Id, who, null, 'API'),
          new ReservationService.Request(who, who, null, 'API')
        }
      );
    }
    Assert.areEqual(ReservationService.MISSING_INPUT, results[0].errorCode);
    Assert.areEqual(
      ReservationService.ITEM_NOT_AVAILABLE,
      results[1].errorCode
    );
    Assert.isTrue(
      results[1].message.contains('Safety Hold'),
      results[1].message
    );
    Assert.areEqual(ReservationService.ITEM_NOT_FOUND, results[2].errorCode);
  }

  @IsTest
  static void userWithoutPermissionGetsFriendlyError() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    User plain = TestDataFactory.createUser('plain', new List<String>());
    List<ReservationService.Result> results;
    System.runAs(plain) {
      results = ReservationService.reserve(
        new List<ReservationService.Request>{
          new ReservationService.Request(itemId, who, null, 'API')
        }
      );
    }
    Assert.isFalse(results[0].success);
    Assert.areEqual(ReservationService.NO_ACCESS, results[0].errorCode);
    Assert.areEqual(0, [SELECT COUNT() FROM Loan__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void invocableReturnsOutputs() {
    ReservationInvocable.Input input = new ReservationInvocable.Input();
    input.itemId = items()[0].Id;
    input.borrowerId = borrowerId();
    List<ReservationInvocable.Output> outputs;
    System.runAs(staff()) {
      outputs = ReservationInvocable.reserve(
        new List<ReservationInvocable.Input>{ input, input }
      );
    }
    Assert.isTrue(outputs[0].success);
    Assert.isNotNull(outputs[0].loanId);
    Assert.isFalse(outputs[1].success);
    Assert.areEqual(
      'Intake Flow',
      [SELECT Channel__c FROM Loan__c WITH SYSTEM_MODE LIMIT 1].Channel__c
    );
  }

  private static RestResponse callRest(String body) {
    RestRequest req = new RestRequest();
    req.requestURI = '/services/apexrest/careloop/v1/reservations';
    req.httpMethod = 'POST';
    req.requestBody = Blob.valueOf(body);
    RestContext.request = req;
    RestContext.response = new RestResponse();
    ReservationRestResource.reserve();
    return RestContext.response;
  }

  @IsTest
  static void restEndpointStatusCodes() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    String body = JSON.serialize(
      new Map<String, Object>{
        'itemId' => itemId,
        'borrowerId' => who,
        'dueDate' => '2030-01-31'
      }
    );
    System.runAs(staff()) {
      RestResponse first = callRest(body);
      Assert.areEqual(201, first.statusCode, first.responseBody.toString());
      Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(
        first.responseBody.toString()
      );
      Assert.isNotNull(parsed.get('loanId'));

      RestResponse second = callRest(body);
      Assert.areEqual(
        409,
        second.statusCode,
        'Second request for the same item is a conflict'
      );

      Assert.areEqual(400, callRest('not json').statusCode);
      Assert.areEqual(400, callRest('{"borrowerId":"' + who + '"}').statusCode);
      String unknown = JSON.serialize(
        new Map<String, Object>{ 'itemId' => who, 'borrowerId' => who }
      );
      Assert.areEqual(404, callRest(unknown).statusCode);
    }
    Assert.areEqual(
      Date.newInstance(2030, 1, 31),
      [SELECT Due_Date__c FROM Loan__c WITH SYSTEM_MODE LIMIT 1].Due_Date__c
    );
  }

  @IsTest
  static void restEndpointForbiddenWithoutPermission() {
    Id itemId = items()[0].Id;
    Id who = borrowerId();
    User plain = TestDataFactory.createUser('plain', new List<String>());
    System.runAs(plain) {
      RestResponse res = callRest(
        JSON.serialize(
          new Map<String, Object>{ 'itemId' => itemId, 'borrowerId' => who }
        )
      );
      Assert.areEqual(403, res.statusCode);
    }
  }

  @IsTest
  static void triggerStampsCheckoutAndReturnDates() {
    Id itemId = items()[0].Id;
    Loan__c loan = TestDataFactory.newLoan(itemId, borrowerId(), 'Reserved');
    insert as system loan;
    loan.Status__c = 'On Loan';
    update as system loan;
    loan = [
      SELECT Status__c, Checked_Out_On__c, Due_Date__c
      FROM Loan__c
      WHERE Id = :loan.Id
      WITH SYSTEM_MODE
    ];
    Assert.isNotNull(loan.Checked_Out_On__c);
    Assert.isNotNull(loan.Due_Date__c);
    loan.Status__c = 'Returned';
    update as system loan;
    Assert.isNotNull(
      [SELECT Returned_On__c FROM Loan__c WHERE Id = :loan.Id WITH SYSTEM_MODE]
      .Returned_On__c
    );
  }
}
