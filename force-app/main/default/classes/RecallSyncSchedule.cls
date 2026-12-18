/**
 * Starts a recall sync on a schedule. Not scheduled by default: the relay has no public URL yet
 * (docs/blocked.md B-001). To schedule daily at 06:00:
 *   System.schedule('CareLoop recall sync', '0 0 6 * * ?', new RecallSyncSchedule());
 */
public with sharing class RecallSyncSchedule implements Schedulable {
  public void execute(SchedulableContext context) {
    RecallSyncJob.start();
  }
}
