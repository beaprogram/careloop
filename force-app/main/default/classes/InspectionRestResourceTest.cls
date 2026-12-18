@IsTest
private class InspectionRestResourceTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    Equipment_Item__c item = TestDataFactory.createItems(
      m.Id,
      1,
      'Available'
    )[0];
    item.Asset_Tag__c = 'API-TEST-1';
    update as system item;
  }

  private static Map<String, Object> post(String body) {
    RestRequest req = new RestRequest();
    req.requestURI = '/services/apexrest/careloop/v1/inspections';
    req.httpMethod = 'POST';
    req.requestBody = Blob.valueOf(body);
    RestContext.request = req;
    RestContext.response = new RestResponse();
    InspectionRestResource.receive();
    Map<String, Object> result = (Map<String, Object>) JSON.deserializeUntyped(
      RestContext.response.responseBody.toString()
    );
    result.put('httpStatus', RestContext.response.statusCode);
    return result;
  }

  private static String body(String id, String at, String result) {
    return '{"messageId":"' +
      id +
      '","assetTag":"API-TEST-1","inspectedAt":"' +
      at +
      '","result":"' +
      result +
      '","inspectorRef":"INSP-01"}';
  }

  @IsTest
  static void appliedThenDuplicateThenLateOlderMessage() {
    System.runAs(TestDataFactory.integrationUser()) {
      Map<String, Object> first = post(
        body('evt-2', '2026-12-10T15:00:00Z', 'Needs Repair')
      );
      Assert.areEqual(201, first.get('httpStatus'));
      Assert.areEqual('applied', first.get('status'));

      Map<String, Object> repeat = post(
        body('evt-2', '2026-12-10T15:00:00Z', 'Needs Repair')
      );
      Assert.areEqual(200, repeat.get('httpStatus'));
      Assert.areEqual('duplicate', repeat.get('status'));
      Assert.areEqual(first.get('inspectionId'), repeat.get('inspectionId'));

      Map<String, Object> late = post(
        body('evt-1', '2026-12-09T09:30:00-04:00', 'Pass')
      );
      Assert.areEqual(201, late.get('httpStatus'));
      Assert.areEqual('stored_not_applied', late.get('status'));
    }
    Equipment_Item__c i = [
      SELECT Last_Inspection_At__c, Last_Inspection_Result__c
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = 'API-TEST-1'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(
      Datetime.newInstanceGmt(2026, 12, 10, 15, 0, 0),
      i.Last_Inspection_At__c
    );
    Assert.areEqual('Needs Repair', i.Last_Inspection_Result__c);
  }

  @IsTest
  static void badRequests() {
    System.runAs(TestDataFactory.integrationUser()) {
      Assert.areEqual(400, post('not json').get('httpStatus'));
      Assert.areEqual(400, post('{"assetTag":"API-TEST-1"}').get('httpStatus'));
      Map<String, Object> unknown = post(
        body('evt-9', '2026-12-10T15:00:00Z', 'Pass')
          .replace('API-TEST-1', 'NOPE')
      );
      Assert.areEqual(404, unknown.get('httpStatus'));
      Assert.areEqual('ITEM_NOT_FOUND', unknown.get('errorCode'));
    }
  }

  @IsTest
  static void missingPermissionIs403() {
    System.runAs(TestDataFactory.createUser('noperm', new List<String>())) {
      Map<String, Object> r = post(
        body('evt-3', '2026-12-10T15:00:00Z', 'Pass')
      );
      Assert.areEqual(403, r.get('httpStatus'));
      Assert.areEqual('NO_ACCESS', r.get('errorCode'));
    }
  }
}
