// CareLoop synthetic seed data. Fictional people, example.com emails, 555 phone numbers.
// Run: sf apex run --file scripts/apex/seed.apex --target-org careloop-dev
// Safe to run twice: it stops if the seed asset tags already exist.
// Runs in user mode (anonymous Apex cannot use system mode). Assign CareLoop_Admin first.

if (
  [
    SELECT COUNT()
    FROM Equipment_Item__c
    WHERE Asset_Tag__c = 'CL-0001'
    WITH USER_MODE
  ] > 0
) {
  System.debug(LoggingLevel.WARN, 'Seed data already present. Nothing to do.');
  return;
}

// Some model names below are taken from public Government of Canada recall notices so the
// recall matching demo has realistic overlaps. The lending program and its inventory are fictional.
List<Equipment_Model__c> models = new List<Equipment_Model__c>{
  new Equipment_Model__c(
    Name = 'Northwind Glide 2',
    Manufacturer__c = 'Northwind Mobility',
    Model_Name__c = 'Glide 2',
    Category__c = 'Rollator'
  ),
  new Equipment_Model__c(
    Name = 'Harbourline Basic Walker',
    Manufacturer__c = 'Harbourline',
    Model_Name__c = 'Basic Folding Walker',
    Category__c = 'Walker'
  ),
  new Equipment_Model__c(
    Name = 'Tidewater TW-18 Wheelchair',
    Manufacturer__c = 'Tidewater Care',
    Model_Name__c = 'TW-18 Transport Wheelchair',
    Category__c = 'Wheelchair'
  ),
  new Equipment_Model__c(
    Name = 'Bayside Bath Seat',
    Manufacturer__c = 'Bayside Home',
    Model_Name__c = 'Adjustable Bath Seat',
    Category__c = 'Bath Seat'
  ),
  new Equipment_Model__c(
    Name = 'Medline Bariatric Rollator',
    Manufacturer__c = 'Medline',
    Model_Name__c = 'Bariatric Rollator',
    Category__c = 'Rollator'
  ),
  new Equipment_Model__c(
    Name = 'Raz Shower Commode Chair',
    Manufacturer__c = 'Raz Design',
    Model_Name__c = 'Shower Commode Chair',
    Category__c = 'Shower Commode'
  ),
  new Equipment_Model__c(
    Name = 'TiLite Manual Wheelchair',
    Manufacturer__c = 'TiLite',
    Model_Name__c = 'Manual Wheelchair',
    Category__c = 'Wheelchair'
  ),
  new Equipment_Model__c(
    Name = 'PCP Bathtub Transfer Bench',
    Manufacturer__c = 'PCP',
    Model_Name__c = 'Folding Bathtub Transfer Bench',
    Category__c = 'Transfer Bench'
  )
};
insert as user models;

List<String> firstNames = new List<String>{
  'Avery',
  'Jordan',
  'Morgan',
  'Riley',
  'Casey',
  'Quinn',
  'Rowan',
  'Emerson',
  'Hayden',
  'Sasha',
  'Robin',
  'Jesse'
};
List<String> lastNames = new List<String>{
  'Marchetti',
  'Okafor',
  'Lindqvist',
  'Tremblay',
  'Nakamura',
  'Fraser',
  'Delacroix',
  'Abernathy',
  'Kowalczyk',
  'Ferreira',
  'MacIsaac',
  'Oyelaran'
};
List<Contact> borrowers = new List<Contact>();
for (Integer i = 0; i < 12; i++) {
  String n = String.valueOf(i + 1).leftPad(3, '0');
  borrowers.add(
    new Contact(
      FirstName = firstNames[i],
      LastName = lastNames[i],
      Email = 'borrower' + n + '@example.com',
      Phone = '902-555-01' + String.valueOf(i + 10),
      Borrower_Key__c = 'SEED-B-' + n,
      Description = 'Synthetic demo borrower. Not a real person.'
    )
  );
}
insert as user borrowers;

List<Equipment_Item__c> items = new List<Equipment_Item__c>();
for (Integer i = 0; i < 32; i++) {
  String n = String.valueOf(i + 1).leftPad(4, '0');
  items.add(
    new Equipment_Item__c(
      Equipment_Model__c = models[Math.mod(i, models.size())].Id,
      Asset_Tag__c = 'CL-' + n,
      Serial_Number__c = 'SYN' + String.valueOf(700000 + i * 37),
      Status__c = 'Available'
    )
  );
}
insert as user items;

// 10 loans on loan (2 overdue), 2 reservations, 3 returned.
List<Loan__c> loans = new List<Loan__c>();
List<Equipment_Item__c> itemUpdates = new List<Equipment_Item__c>();
for (Integer i = 0; i < 15; i++) {
  Equipment_Item__c item = items[i];
  Loan__c loan = new Loan__c(
    Equipment_Item__c = item.Id,
    Borrower__c = borrowers[Math.mod(i, borrowers.size())].Id,
    Channel__c = 'Data Load'
  );
  if (i < 10) {
    Integer daysAgo = (i < 2) ? 40 : 5 + i;
    loan.Status__c = 'On Loan';
    loan.Reserved_On__c = Datetime.now().addDays(-daysAgo - 1);
    loan.Checked_Out_On__c = Datetime.now().addDays(-daysAgo);
    loan.Due_Date__c = Date.today().addDays(28 - daysAgo);
    item.Status__c = 'On Loan';
  } else if (i < 12) {
    loan.Status__c = 'Reserved';
    loan.Reserved_On__c = Datetime.now();
    loan.Due_Date__c = Date.today().addDays(28);
    item.Status__c = 'Reserved';
  } else {
    loan.Status__c = 'Returned';
    loan.Reserved_On__c = Datetime.now().addDays(-60);
    loan.Checked_Out_On__c = Datetime.now().addDays(-59);
    loan.Due_Date__c = Date.today().addDays(-31);
    loan.Returned_On__c = Datetime.now().addDays(-33);
  }
  loans.add(loan);
  itemUpdates.add(item);
}
insert as user loans;
update as user itemUpdates;
System.debug(
  LoggingLevel.INFO,
  'Seeded ' +
    models.size() +
    ' models, ' +
    borrowers.size() +
    ' borrowers, ' +
    items.size() +
    ' items, ' +
    loans.size() +
    ' loans.'
);
