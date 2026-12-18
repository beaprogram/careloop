@IsTest
private class ItemSearchControllerTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    Equipment_Model__c w = TestDataFactory.createModel(
      'Tidewater Care',
      'TW-18',
      'Wheelchair'
    );
    TestDataFactory.createItems(m.Id, 3, 'Available');
    TestDataFactory.createItems(w.Id, 2, 'Available');
    TestDataFactory.createItems(w.Id, 1, 'On Loan');
    TestDataFactory.createBorrowers(1);
  }

  @IsTest
  static void categoriesComeFromPicklist() {
    List<String> categories = ItemSearchController.getCategories();
    Assert.isTrue(categories.contains('Wheelchair'));
    Assert.isTrue(categories.contains('Bath Seat'));
  }

  @IsTest
  static void searchReturnsOnlyAvailableItems() {
    System.runAs(TestDataFactory.staffUser()) {
      Assert.areEqual(5, ItemSearchController.searchItems('', null).size());
      Assert.areEqual(
        2,
        ItemSearchController.searchItems('', 'Wheelchair').size()
      );
      Assert.areEqual(
        3,
        ItemSearchController.searchItems('Glide', null).size()
      );
      List<ItemSearchController.ItemRow> one = ItemSearchController.searchItems(
        'Glide',
        'Rollator'
      );
      Assert.areEqual('Rollator', one[0].category);
      Assert.isNotNull(one[0].assetTag);
    }
  }

  @IsTest
  static void reserveSucceedsThenConflicts() {
    Id itemId = [
      SELECT Id
      FROM Equipment_Item__c
      WHERE Status__c = 'Available'
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .Id;
    Id borrowerId = [SELECT Id FROM Contact WITH SYSTEM_MODE LIMIT 1].Id;
    System.runAs(TestDataFactory.staffUser()) {
      Id loanId = ItemSearchController.reserveItem(
        itemId,
        borrowerId,
        Date.today().addDays(10)
      );
      Assert.isNotNull(loanId);
      try {
        ItemSearchController.reserveItem(itemId, borrowerId, null);
        Assert.fail('Second reserve should fail');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('no longer available'),
          e.getMessage()
        );
      }
    }
    Assert.areEqual(
      'Lightning Console',
      [SELECT Channel__c FROM Loan__c WITH SYSTEM_MODE LIMIT 1].Channel__c
    );
  }

  @IsTest
  static void searchWithoutPermissionThrowsFriendlyError() {
    System.runAs(TestDataFactory.createUser('plain', new List<String>())) {
      try {
        ItemSearchController.searchItems('', null);
        Assert.fail('Should throw');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('CareLoop Staff'),
          e.getMessage()
        );
      }
    }
  }
}
