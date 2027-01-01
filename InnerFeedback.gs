function createInnerFeedback() {
  const settings = PropertiesService.getUserProperties();
  const savedId = settings.getProperty('innerFeedbackId');
  const form = savedId
    ? FormApp.openById(savedId)
    : FormApp.create('Help shape theinner', false);

  if (!savedId) settings.setProperty('innerFeedbackId', form.getId());
  if (!settings.getProperty('innerFeedbackReady')) {
    if (form.getResponses().length) throw new Error('Existing responses found. Check the form before editing.');
    // Rebuild only an unfinished draft created by this script.
    while (form.getItems().length) form.deleteItem(0);
    form.setDescription(
      'theinner is a private journal for iPhone. What would make it useful to you? ' +
      'This takes about two minutes, even if you have never tried theinner. ' +
      'The form does not collect email addresses. Please leave out names, health details and journal entries.'
    );
    form.setCollectEmail(false);
    form.setLimitOneResponsePerUser(false);
    form.setPublishingSummary(false);
    form.setShowLinkToRespondAgain(false);
    form.setConfirmationMessage('Thank you! Your feedback will help Tigran decide what to build next.');

    function single(title, options) {
      return form.addMultipleChoiceItem().setTitle(title).setChoiceValues(options).setRequired(true);
    }

    single('How often have you written or recorded personal reflections in the past month?', [
      'Most days', 'A few times a week', 'A few times this month', 'Once', 'Never'
    ]);

    form.addParagraphTextItem()
      .setTitle('What would you most like a journal app to help you with?')
      .setHelpText('Think of a recent situation when you would have opened it. A sentence is enough.');

    form.addCheckboxItem()
      .setTitle('Which features would you use most?')
      .setHelpText('Choose up to three.')
      .setChoiceValues([
        'Quick mood, sleep and energy check-ins',
        'Voice notes with automatic transcription',
        'Personal follow-up questions based on earlier entries',
        'Weekly summaries and patterns',
        'A personal guide to what helps me focus or recover',
        'Small experiments to try new routines',
        'Weekend planning and ideas for rest',
        'Practical tips, podcasts and videos'
      ])
      .showOtherOption(true)
      .setValidation(FormApp.createCheckboxValidation().requireSelectAtMost(3).build())
      .setRequired(true);

    single('If theinner met your needs, how would you prefer to pay?', [
      'I would only use a free version', 'One-time purchase', 'Monthly subscription',
      'Annual subscription', 'No preference', 'I would not use this app'
    ]);

    single('What is the most you would pay per month for theinner in US dollars?', [
      '$0', '$1–2', '$3–5', '$6–9', '$10–14', '$15 or more', 'I’m not sure yet'
    ]).setHelpText('Choose $0 if you would not subscribe.');

    form.addTextItem()
      .setTitle('If you prefer a one-time purchase, what price would feel fair?')
      .setHelpText('Optional. Please include the currency.');

    form.addParagraphTextItem()
      .setTitle('What’s missing, or what might stop you from using theinner?')
      .setHelpText('Optional. A short answer is fine.');

    form.setPublished(true);
    settings.setProperty('innerFeedbackReady', 'yes');
  }
  console.log('Public feedback link: ' + form.getPublishedUrl());
}
