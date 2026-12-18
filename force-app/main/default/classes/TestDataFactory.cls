/**
 * Builds synthetic test records. No real people and no health information.
 */
@IsTest
public class TestDataFactory {
  private static Integer counter = 0;

  private static String nextKey() {
    counter++;
    return String.valueOf(counter) +
      '-' +
      String.valueOf(Crypto.getRandomInteger()).replace('-', '');
  }

  public static User createUser(String alias, List<String> permissionSetNames) {
    Profile p = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Standard User'
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    String unique = nextKey();
    User u = new User(
      Alias = alias.left(8),
      Email = alias + unique + '@example.com',
      Username = alias + unique + '@careloop.example.com',
      LastName = 'Synthetic ' + alias,
      FirstName = 'Test',
      ProfileId = p.Id,
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_CA',
      TimeZoneSidKey = 'America/Halifax'
    );
    // Setup objects (User, PermissionSetAssignment) get their own runAs context so tests can
    // mix them with record DML without MIXED_DML_OPERATION errors.
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system u;
      assignPermissionSets(u.Id, permissionSetNames);
    }
    return u;
  }

  public static void assignPermissionSets(
    Id userId,
    List<String> permissionSetNames
  ) {
    if (permissionSetNames == null || permissionSetNames.isEmpty()) {
      return;
    }
    List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
    for (PermissionSet ps : [
      SELECT Id
      FROM PermissionSet
      WHERE Name IN :permissionSetNames
      WITH SYSTEM_MODE
    ]) {
      assignments.add(
        new PermissionSetAssignment(
          AssigneeId = userId,
          PermissionSetId = ps.Id
        )
      );
    }
    insert as system assignments;
  }

  public static User staffUser() {
    return createUser('staff', new List<String>{ 'CareLoop_Staff' });
  }

  public static User integrationUser() {
    return createUser('integ', new List<String>{ 'CareLoop_Integration' });
  }

  public static User reviewerUser() {
    return createUser(
      'review',
      new List<String>{ 'CareLoop_Staff', 'CareLoop_Safety_Reviewer' }
    );
  }

  public static Equipment_Model__c createModel(
    String manufacturer,
    String modelName,
    String category
  ) {
    Equipment_Model__c m = new Equipment_Model__c(
      Name = (manufacturer + ' ' + modelName).left(80),
      Manufacturer__c = manufacturer,
      Model_Name__c = modelName,
      Category__c = category
    );
    insert as system m;
    return m;
  }

  public static List<Equipment_Item__c> createItems(
    Id modelId,
    Integer count,
    String status
  ) {
    List<Equipment_Item__c> items = new List<Equipment_Item__c>();
    for (Integer i = 0; i < count; i++) {
      items.add(
        new Equipment_Item__c(
          Equipment_Model__c = modelId,
          Asset_Tag__c = 'T-' + nextKey(),
          Serial_Number__c = 'SN-' + nextKey(),
          Status__c = status
        )
      );
    }
    insert as system items;
    return items;
  }

  public static List<Contact> createBorrowers(Integer count) {
    List<Contact> borrowers = new List<Contact>();
    for (Integer i = 0; i < count; i++) {
      borrowers.add(
        new Contact(
          FirstName = 'Synthetic',
          LastName = 'Borrower ' + i,
          Email = 'borrower' + nextKey() + '@example.com',
          Borrower_Key__c = 'B-' + nextKey()
        )
      );
    }
    insert as system borrowers;
    return borrowers;
  }

  public static Loan__c newLoan(Id itemId, Id borrowerId, String status) {
    return new Loan__c(
      Equipment_Item__c = itemId,
      Borrower__c = borrowerId,
      Status__c = status
    );
  }
}
