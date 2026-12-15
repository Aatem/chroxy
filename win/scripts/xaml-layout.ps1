# Chroxy (Windows): WPF XAML-разметка главного окна по гайдлайнам Microsoft Windows 11 / Fluent 2 (подключается из gui.ps1).

$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Chroxy"
        Width="660" Height="760" MinWidth="600" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True"
        TextOptions.TextFormattingMode="Display"
        Background="{DynamicResource SolidBackgroundFillColorBaseBrush}"
        Foreground="{DynamicResource TextFillColorPrimaryBrush}"
        FontFamily="Segoe UI Variable Text, Segoe UI Variable, Segoe UI">
    <Window.Resources>
        <!-- Базовые токены Fluent 2 (Light по умолчанию; переопределяются динамически в gui-theme.ps1) -->
        <SolidColorBrush x:Key="SolidBackgroundFillColorBaseBrush" Color="#FFF3F3F3"/>
        <SolidColorBrush x:Key="LayerFillColorDefaultBrush" Color="#FFFBFBFB"/>
        <SolidColorBrush x:Key="CardBackgroundFillColorDefaultBrush" Color="#FFFFFFFF"/>
        <SolidColorBrush x:Key="CardBackgroundFillColorSecondaryBrush" Color="#06000000"/>
        <SolidColorBrush x:Key="CardStrokeColorDefaultBrush" Color="#0F000000"/>
        <SolidColorBrush x:Key="DividerStrokeColorDefaultBrush" Color="#0F000000"/>
        <SolidColorBrush x:Key="FlyoutBackgroundBrush" Color="#FFFCFCFC"/>

        <SolidColorBrush x:Key="TextFillColorPrimaryBrush" Color="#E4000000"/>
        <SolidColorBrush x:Key="TextFillColorSecondaryBrush" Color="#9E000000"/>
        <SolidColorBrush x:Key="TextFillColorTertiaryBrush" Color="#72000000"/>
        <SolidColorBrush x:Key="TextFillColorDisabledBrush" Color="#5C000000"/>
        <SolidColorBrush x:Key="TextOnAccentFillColorPrimaryBrush" Color="#FFFFFFFF"/>

        <SolidColorBrush x:Key="ControlFillColorDefaultBrush" Color="#B3FFFFFF"/>
        <SolidColorBrush x:Key="ControlFillColorSecondaryBrush" Color="#80F9F9F9"/>
        <SolidColorBrush x:Key="ControlFillColorTertiaryBrush" Color="#4DF9F9F9"/>
        <SolidColorBrush x:Key="ControlFillColorDisabledBrush" Color="#4DF9F9F9"/>
        <SolidColorBrush x:Key="ControlFillColorInputActiveBrush" Color="#FFFFFFFF"/>
        <SolidColorBrush x:Key="SubtleFillColorSecondaryBrush" Color="#09000000"/>
        <SolidColorBrush x:Key="SubtleFillColorTertiaryBrush" Color="#06000000"/>
        <SolidColorBrush x:Key="ControlStrokeColorDefaultBrush" Color="#0F000000"/>
        <SolidColorBrush x:Key="ControlStrokeColorSecondaryBrush" Color="#29000000"/>
        <SolidColorBrush x:Key="ControlStrongStrokeColorDefaultBrush" Color="#72000000"/>
        <LinearGradientBrush x:Key="ControlElevationBorderBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#0F000000" Offset="0"/>
            <GradientStop Color="#0F000000" Offset="0.9"/>
            <GradientStop Color="#29000000" Offset="1"/>
        </LinearGradientBrush>
        <SolidColorBrush x:Key="SystemFillColorOnStatusBrush" Color="#FFFFFFFF"/>

        <SolidColorBrush x:Key="AccentFillColorDefaultBrush" Color="#FF005FB8"/>
        <SolidColorBrush x:Key="AccentFillColorSecondaryBrush" Color="#E6005FB8"/>
        <SolidColorBrush x:Key="AccentFillColorTertiaryBrush" Color="#CC005FB8"/>
        <SolidColorBrush x:Key="AccentTextFillColorPrimaryBrush" Color="#FF003E92"/>
        <SolidColorBrush x:Key="FocusStrokeColorOuterBrush" Color="#E4000000"/>

        <SolidColorBrush x:Key="SystemFillColorSuccessBrush" Color="#FF0F7B0F"/>
        <SolidColorBrush x:Key="SystemFillColorSuccessBackgroundBrush" Color="#FFDFF6DD"/>
        <SolidColorBrush x:Key="SystemFillColorSuccessBorderBrush" Color="#2E0F7B0F"/>
        <SolidColorBrush x:Key="SystemFillColorCautionBrush" Color="#FF9D5D00"/>
        <SolidColorBrush x:Key="SystemFillColorCautionBackgroundBrush" Color="#FFFFF4CE"/>
        <SolidColorBrush x:Key="SystemFillColorCautionBorderBrush" Color="#339D5D00"/>
        <SolidColorBrush x:Key="SystemFillColorCriticalBrush" Color="#FFC42B1C"/>
        <SolidColorBrush x:Key="SystemFillColorCriticalBackgroundBrush" Color="#FFFDE7E9"/>
        <SolidColorBrush x:Key="SystemFillColorCriticalBorderBrush" Color="#33C42B1C"/>
        <SolidColorBrush x:Key="SystemFillColorAttentionBrush" Color="#FF005FB8"/>
        <SolidColorBrush x:Key="SystemFillColorAttentionBackgroundBrush" Color="#FFEAF3FC"/>
        <SolidColorBrush x:Key="SystemFillColorAttentionBorderBrush" Color="#33005FB8"/>
        <SolidColorBrush x:Key="SystemFillColorAiBrush" Color="#FF744DA9"/>
        <SolidColorBrush x:Key="SystemFillColorAiBackgroundBrush" Color="#FFF3EEFA"/>
        <SolidColorBrush x:Key="SystemFillColorAiBorderBrush" Color="#33744DA9"/>
        <SolidColorBrush x:Key="SystemFillColorNeutralBrush" Color="#72000000"/>
        <SolidColorBrush x:Key="SystemFillColorNeutralBackgroundBrush" Color="#09000000"/>
        <SolidColorBrush x:Key="SystemFillColorNeutralBorderBrush" Color="#14000000"/>

        <!-- Доступная рамка клавиатурного фокуса (Fluent 2 FocusVisual) -->
        <Style x:Key="FluentFocusVisual">
            <Setter Property="Control.Template">
                <Setter.Value>
                    <ControlTemplate>
                        <Border Margin="-2"
                                CornerRadius="4"
                                BorderThickness="2"
                                BorderBrush="{DynamicResource FocusStrokeColorOuterBrush}"
                                SnapsToDevicePixels="True"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent Standard Button (CornerRadius 4px, ElevationBorder) -->
        <Style TargetType="Button">
            <Setter Property="Background" Value="{DynamicResource ControlFillColorDefaultBrush}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource ControlElevationBorderBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,5"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bdSubtle"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdSubtle" Property="Background" Value="{DynamicResource ControlFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bdSubtle" Property="Background" Value="{DynamicResource ControlFillColorTertiaryBrush}"/>
                                <Setter TargetName="bdSubtle" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bdSubtle" Property="Background" Value="{DynamicResource ControlFillColorDisabledBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                                <Setter TargetName="bdSubtle" Property="Opacity" Value="0.65"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent Accent Button (CornerRadius 4px) -->
        <Style x:Key="PrimaryButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextOnAccentFillColorPrimaryBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bdPrimary"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdPrimary" Property="Background" Value="{DynamicResource AccentFillColorSecondaryBrush}"/>
                                <Setter TargetName="bdPrimary" Property="BorderBrush" Value="{DynamicResource AccentFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bdPrimary" Property="Background" Value="{DynamicResource AccentFillColorTertiaryBrush}"/>
                                <Setter TargetName="bdPrimary" Property="BorderBrush" Value="{DynamicResource AccentFillColorTertiaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bdPrimary" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent Subtle Button (CornerRadius 4px) -->
        <Style x:Key="GhostButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="Padding" Value="10,5"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bdGhost"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdGhost" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bdGhost" Property="Background" Value="{DynamicResource SubtleFillColorTertiaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent Critical Subtle Button (CornerRadius 4px) -->
        <Style x:Key="DangerGhostButton" TargetType="Button" BasedOn="{StaticResource GhostButton}">
            <Setter Property="Foreground" Value="{DynamicResource SystemFillColorCriticalBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bdDangerGhost"
                                Background="{TemplateBinding Background}"
                                CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdDangerGhost" Property="Background" Value="{DynamicResource SystemFillColorCriticalBackgroundBrush}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bdDangerGhost" Property="Opacity" Value="0.8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bdDangerGhost" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Компактная кнопка подсказки ⓘ -->
        <Style x:Key="InfoHintButton" TargetType="Button">
            <Setter Property="Width" Value="20"/>
            <Setter Property="Height" Value="20"/>
            <Setter Property="MinWidth" Value="20"/>
            <Setter Property="MinHeight" Value="20"/>
            <Setter Property="Padding" Value="0"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorSecondaryBrush}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="ToolTip" Value="Подробнее"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bdInfo"
                                Width="20"
                                Height="20"
                                CornerRadius="10"
                                Background="{TemplateBinding Background}">
                            <Grid Width="14" Height="14" HorizontalAlignment="Center" VerticalAlignment="Center">
                                <Ellipse Stroke="{TemplateBinding Foreground}" StrokeThickness="1.25"/>
                                <Path Data="M 7,4.2 L 7,4.6 M 7,6.6 L 7,10"
                                      Stroke="{TemplateBinding Foreground}"
                                      StrokeThickness="1.35"
                                      StrokeStartLineCap="Round"
                                      StrokeEndLineCap="Round"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdInfo" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource AccentTextFillColorPrimaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bdInfo" Property="Background" Value="{DynamicResource SubtleFillColorTertiaryBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent TextBox (CornerRadius 4px + акцентная нижняя грань 2px в фокусе) -->
        <Style TargetType="TextBox">
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="CaretBrush" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="Background" Value="{DynamicResource ControlFillColorDefaultBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource ControlStrokeColorDefaultBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="bdTxt"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                ClipToBounds="True">
                            <Grid>
                                <TextBlock x:Name="txtPlaceholder"
                                           Text="{TemplateBinding Tag}"
                                           Foreground="{DynamicResource TextFillColorTertiaryBrush}"
                                           IsHitTestVisible="False"
                                           VerticalAlignment="Center"
                                           Margin="{TemplateBinding Padding}"
                                           Visibility="Collapsed"/>
                                <ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                                <Border x:Name="bdTxtBottom"
                                        Height="1"
                                        VerticalAlignment="Bottom"
                                        Background="{DynamicResource ControlStrongStrokeColorDefaultBrush}"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Text" Value="">
                                <Setter TargetName="txtPlaceholder" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdTxt" Property="Background" Value="{DynamicResource ControlFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="bdTxt" Property="Background" Value="{DynamicResource ControlFillColorInputActiveBrush}"/>
                                <Setter TargetName="bdTxtBottom" Property="Height" Value="2"/>
                                <Setter TargetName="bdTxtBottom" Property="Background" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bdTxt" Property="Background" Value="{DynamicResource ControlFillColorDisabledBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                                <Setter TargetName="bdTxtBottom" Property="Opacity" Value="0.35"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Многострочный журнал операций -->
        <Style x:Key="MultilineLogBox" TargetType="TextBox">
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorSecondaryBrush}"/>
            <Setter Property="Background" Value="{DynamicResource LayerFillColorDefaultBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource CardStrokeColorDefaultBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="bdLog"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4">
                            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalAlignment="Stretch" Margin="{TemplateBinding Padding}"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent PasswordBox -->
        <Style TargetType="PasswordBox">
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="CaretBrush" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="Background" Value="{DynamicResource ControlFillColorDefaultBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource ControlStrokeColorDefaultBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="PasswordBox">
                        <Border x:Name="bdPwd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4"
                                ClipToBounds="True">
                            <Grid>
                                <ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                                <Border x:Name="bdPwdBottom"
                                        Height="1"
                                        VerticalAlignment="Bottom"
                                        Background="{DynamicResource ControlStrongStrokeColorDefaultBrush}"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdPwd" Property="Background" Value="{DynamicResource ControlFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="bdPwd" Property="Background" Value="{DynamicResource ControlFillColorInputActiveBrush}"/>
                                <Setter TargetName="bdPwdBottom" Property="Height" Value="2"/>
                                <Setter TargetName="bdPwdBottom" Property="Background" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bdPwd" Property="Background" Value="{DynamicResource ControlFillColorDisabledBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                                <Setter TargetName="bdPwdBottom" Property="Opacity" Value="0.35"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent CheckBox (20x20, CornerRadius 4px) -->
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Grid Background="Transparent">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border x:Name="chkBox"
                                    Grid.Column="0"
                                    Width="20" Height="20"
                                    CornerRadius="4"
                                    BorderThickness="1"
                                    BorderBrush="{DynamicResource ControlStrongStrokeColorDefaultBrush}"
                                    Background="{DynamicResource ControlFillColorDefaultBrush}"
                                    VerticalAlignment="Center">
                                <Path x:Name="chkGlyph"
                                      Data="M 4,10 L 8,14 L 16,6"
                                      Stroke="{DynamicResource TextOnAccentFillColorPrimaryBrush}"
                                      StrokeThickness="1.8"
                                      StrokeStartLineCap="Round"
                                      StrokeEndLineCap="Round"
                                      StrokeLineJoin="Round"
                                      Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter Grid.Column="1"
                                              Margin="8,0,0,0"
                                              VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
                                              RecognizesAccessKey="True"/>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="chkBox" Property="Background" Value="{DynamicResource ControlFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="chkBox" Property="Background" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
                                <Setter TargetName="chkBox" Property="BorderBrush" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
                                <Setter TargetName="chkGlyph" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <MultiTrigger>
                                <MultiTrigger.Conditions>
                                    <Condition Property="IsChecked" Value="True"/>
                                    <Condition Property="IsMouseOver" Value="True"/>
                                </MultiTrigger.Conditions>
                                <Setter TargetName="chkBox" Property="Background" Value="{DynamicResource AccentFillColorSecondaryBrush}"/>
                                <Setter TargetName="chkBox" Property="BorderBrush" Value="{DynamicResource AccentFillColorSecondaryBrush}"/>
                            </MultiTrigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                                <Setter TargetName="chkBox" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Шаблон стрелки и фона для Fluent ComboBox -->
        <ControlTemplate x:Key="ComboBoxToggleButton" TargetType="ToggleButton">
            <Border x:Name="cmbBd"
                    Background="{DynamicResource ControlFillColorDefaultBrush}"
                    BorderBrush="{DynamicResource ControlElevationBorderBrush}"
                    BorderThickness="1"
                    CornerRadius="4">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="28"/>
                    </Grid.ColumnDefinitions>
                    <Path x:Name="cmbArrow"
                          Grid.Column="1"
                          Data="M 0,0 L 4,4 L 8,0"
                          Stroke="{DynamicResource TextFillColorSecondaryBrush}"
                          StrokeThickness="1.5"
                          StrokeStartLineCap="Round"
                          StrokeEndLineCap="Round"
                          StrokeLineJoin="Round"
                          HorizontalAlignment="Center"
                          VerticalAlignment="Center"/>
                </Grid>
            </Border>
            <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter TargetName="cmbBd" Property="Background" Value="{DynamicResource ControlFillColorSecondaryBrush}"/>
                </Trigger>
                <Trigger Property="IsChecked" Value="True">
                    <Setter TargetName="cmbBd" Property="Background" Value="{DynamicResource ControlFillColorTertiaryBrush}"/>
                </Trigger>
                <Trigger Property="IsEnabled" Value="False">
                    <Setter TargetName="cmbBd" Property="Background" Value="{DynamicResource ControlFillColorDisabledBrush}"/>
                    <Setter TargetName="cmbBd" Property="Opacity" Value="0.5"/>
                </Trigger>
            </ControlTemplate.Triggers>
        </ControlTemplate>

        <ControlTemplate x:Key="ComboBoxTextBox" TargetType="TextBox">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" Background="Transparent" VerticalAlignment="Center"/>
        </ControlTemplate>

        <Style TargetType="ComboBoxItem">
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Padding" Value="12,6"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="bdCmbItem" Background="Transparent" CornerRadius="4" Padding="{TemplateBinding Padding}" Margin="2,1">
                            <Grid>
                                <Border x:Name="indCmb" Width="3" Height="16" CornerRadius="1.5" Background="{DynamicResource AccentFillColorDefaultBrush}" HorizontalAlignment="Left" Margin="-6,0,0,0" Visibility="Collapsed"/>
                                <ContentPresenter VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="bdCmbItem" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="bdCmbItem" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                                <Setter TargetName="indCmb" Property="Visibility" Value="Visible"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent ComboBox (CornerRadius 4px, выпадающий список 8px, поддержка IsEditable) -->
        <Style TargetType="ComboBox">
            <Setter Property="Height" Value="32"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="SnapsToDevicePixels" Value="True"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton x:Name="ToggleButton"
                                          Template="{StaticResource ComboBoxToggleButton}"
                                          Focusable="False"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                          ClickMode="Press"/>
                            <ContentPresenter x:Name="ContentSite"
                                              IsHitTestVisible="False"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                              ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"
                                              Margin="10,0,30,0"
                                              VerticalAlignment="Center"
                                              HorizontalAlignment="Left"/>
                            <TextBox x:Name="PART_EditableTextBox"
                                     Style="{x:Null}"
                                     Template="{StaticResource ComboBoxTextBox}"
                                     HorizontalAlignment="Stretch"
                                     VerticalAlignment="Stretch"
                                     Margin="10,0,30,0"
                                     Focusable="True"
                                     Background="Transparent"
                                     Foreground="{TemplateBinding Foreground}"
                                     CaretBrush="{DynamicResource TextFillColorPrimaryBrush}"
                                     Visibility="Hidden"
                                     IsReadOnly="{TemplateBinding IsReadOnly}"/>
                            <Popup x:Name="Popup"
                                   Placement="Bottom"
                                   IsOpen="{TemplateBinding IsDropDownOpen}"
                                   AllowsTransparency="True"
                                   Focusable="False"
                                   PopupAnimation="Slide">
                                <Border x:Name="DropDownBorder"
                                        MinWidth="{TemplateBinding ActualWidth}"
                                        MaxWidth="520"
                                        MaxHeight="{TemplateBinding MaxDropDownHeight}"
                                        Margin="0,4,0,0"
                                        Padding="4"
                                        CornerRadius="8"
                                        Background="{DynamicResource FlyoutBackgroundBrush}"
                                        BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}"
                                        BorderThickness="1">
                                    <ScrollViewer SnapsToDevicePixels="True">
                                        <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEditable" Value="True">
                                <Setter Property="IsTabStop" Value="False"/>
                                <Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/>
                                <Setter TargetName="ContentSite" Property="Visibility" Value="Hidden"/>
                            </Trigger>
                            <Trigger Property="HasItems" Value="False">
                                <Setter TargetName="DropDownBorder" Property="MinHeight" Value="28"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorDisabledBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent ListBox & ListBoxItem -->
        <Style TargetType="ListBox">
            <Setter Property="Background" Value="{DynamicResource LayerFillColorDefaultBrush}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource CardStrokeColorDefaultBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ListBox">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="8"
                                Padding="{TemplateBinding Padding}">
                            <ScrollViewer Focusable="False">
                                <ItemsPresenter/>
                            </ScrollViewer>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ListBoxItem">
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="Padding" Value="12,6"/>
            <Setter Property="Margin" Value="0,1"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ListBoxItem">
                        <Border x:Name="bdListItem" Background="Transparent" CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <Grid>
                                <Border x:Name="indList" Width="3" Height="16" CornerRadius="1.5" Background="{DynamicResource AccentFillColorDefaultBrush}" HorizontalAlignment="Left" Margin="-6,0,0,0" Visibility="Collapsed"/>
                                <ContentPresenter VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bdListItem" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="bdListItem" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                                <Setter TargetName="indList" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent Top NavigationView Tabs -->
        <Style TargetType="TabControl">
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabControl">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>
                            <Border Grid.Row="0" BorderBrush="{DynamicResource DividerStrokeColorDefaultBrush}" BorderThickness="0,0,0,1" Margin="0,0,0,12">
                                <TabPanel IsItemsHost="True"/>
                            </Border>
                            <ContentPresenter Grid.Row="1" ContentSource="SelectedContent"/>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="TabItem">
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorSecondaryBrush}"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource FluentFocusVisual}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabItem">
                        <Border x:Name="bdTab" Background="Transparent" CornerRadius="4" Padding="12,8" Margin="0,0,4,2" Cursor="Hand">
                            <Grid>
                                <ContentPresenter ContentSource="Header" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                <Border x:Name="tabIndicator"
                                        Width="24" Height="3"
                                        CornerRadius="1.5"
                                        Background="{DynamicResource AccentFillColorDefaultBrush}"
                                        HorizontalAlignment="Center"
                                        VerticalAlignment="Bottom"
                                        Margin="0,0,0,-8"
                                        Visibility="Collapsed"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="tabIndicator" Property="Visibility" Value="Visible"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                            <MultiTrigger>
                                <MultiTrigger.Conditions>
                                    <Condition Property="IsMouseOver" Value="True"/>
                                    <Condition Property="IsSelected" Value="False"/>
                                </MultiTrigger.Conditions>
                                <Setter TargetName="bdTab" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
                            </MultiTrigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Fluent SettingsExpander -->
        <Style TargetType="Expander">
            <Setter Property="Foreground" Value="{DynamicResource TextFillColorPrimaryBrush}"/>
            <Setter Property="Background" Value="{DynamicResource CardBackgroundFillColorDefaultBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource CardStrokeColorDefaultBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Expander">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="8">
                            <StackPanel>
                                <ToggleButton IsChecked="{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                              Cursor="Hand"
                                              FocusVisualStyle="{StaticResource FluentFocusVisual}">
                                    <ToggleButton.Template>
                                        <ControlTemplate TargetType="ToggleButton">
                                            <Border x:Name="expHdr" Background="Transparent" CornerRadius="8" Padding="16,12">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ContentPresenter Grid.Column="0" ContentSource="Content" VerticalAlignment="Center"/>
                                                    <Path x:Name="expChevron"
                                                          Grid.Column="1"
                                                          Data="M 0,0 L 4.5,4.5 L 9,0"
                                                          Stroke="{DynamicResource TextFillColorSecondaryBrush}"
                                                          StrokeThickness="1.5"
                                                          StrokeStartLineCap="Round"
                                                          StrokeEndLineCap="Round"
                                                          StrokeLineJoin="Round"
                                                          VerticalAlignment="Center"
                                                          RenderTransformOrigin="0.5,0.5">
                                                        <Path.RenderTransform>
                                                            <RotateTransform Angle="0"/>
                                                        </Path.RenderTransform>
                                                    </Path>
                                                </Grid>
                                            </Border>
                                            <ControlTemplate.Triggers>
                                                <Trigger Property="IsMouseOver" Value="True">
                                                    <Setter TargetName="expHdr" Property="Background" Value="{DynamicResource SubtleFillColorSecondaryBrush}"/>
                                                </Trigger>
                                                <Trigger Property="IsChecked" Value="True">
                                                    <Setter TargetName="expChevron" Property="RenderTransform">
                                                        <Setter.Value>
                                                            <RotateTransform Angle="180"/>
                                                        </Setter.Value>
                                                    </Setter>
                                                </Trigger>
                                            </ControlTemplate.Triggers>
                                        </ControlTemplate>
                                    </ToggleButton.Template>
                                    <ContentPresenter Content="{TemplateBinding Header}"/>
                                </ToggleButton>
                                <ContentPresenter x:Name="ExpandSite" Visibility="Collapsed" Margin="14,0,14,12"/>
                            </StackPanel>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsExpanded" Value="True">
                                <Setter TargetName="ExpandSite" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Тонкий Fluent ProgressBar -->
        <Style TargetType="ProgressBar">
            <Setter Property="Height" Value="3"/>
            <Setter Property="Foreground" Value="{DynamicResource AccentFillColorDefaultBrush}"/>
            <Setter Property="Background" Value="{DynamicResource ControlStrokeColorDefaultBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Grid ClipToBounds="True">
                            <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="1.5"/>
                            <Border x:Name="PART_Indicator" HorizontalAlignment="Left" Background="{TemplateBinding Foreground}" CornerRadius="1.5"/>
                            <Border x:Name="IndeterminateIndicator"
                                    Width="52"
                                    HorizontalAlignment="Left"
                                    Background="{TemplateBinding Foreground}"
                                    CornerRadius="1.5"
                                    Visibility="Collapsed">
                                <Border.RenderTransform>
                                    <TranslateTransform x:Name="IndeterminateTransform" X="-56"/>
                                </Border.RenderTransform>
                            </Border>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsIndeterminate" Value="True">
                                <Setter TargetName="PART_Indicator" Property="Visibility" Value="Collapsed"/>
                                <Setter TargetName="IndeterminateIndicator" Property="Visibility" Value="Visible"/>
                                <Trigger.EnterActions>
                                    <BeginStoryboard x:Name="IndeterminateStoryboard">
                                        <Storyboard RepeatBehavior="Forever">
                                            <DoubleAnimation Storyboard.TargetName="IndeterminateIndicator"
                                                             Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)"
                                                             From="-56"
                                                             To="168"
                                                             Duration="0:0:1.2"/>
                                        </Storyboard>
                                    </BeginStoryboard>
                                </Trigger.EnterActions>
                                <Trigger.ExitActions>
                                    <StopStoryboard BeginStoryboardName="IndeterminateStoryboard"/>
                                </Trigger.ExitActions>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Тонкий современный ScrollBar -->
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="8"/>
            <Setter Property="MinWidth" Value="8"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="Transparent">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="sbThumb" Background="{DynamicResource ControlStrongStrokeColorDefaultBrush}" Opacity="0.45" CornerRadius="4" Margin="2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="sbThumb" Property="Opacity" Value="0.75"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid Margin="16,12,16,12">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Шапка (Typography: Subtitle 20px + Caption 12px) -->
        <Grid Grid.Row="0" Margin="0,0,0,12">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <StackPanel Grid.Row="0" Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                <Image x:Name="ImgAppIcon" Width="24" Height="24" Margin="0,0,8,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
                <TextBlock Text="Chroxy" FontFamily="Segoe UI Variable Display, Segoe UI Variable, Segoe UI" FontSize="20" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtVersion" Text="v1.3" FontSize="12" Foreground="{DynamicResource TextFillColorTertiaryBrush}" VerticalAlignment="Bottom" Margin="8,0,0,2"/>
                <Button x:Name="BtnCheckUpdate" Content="↻" Style="{StaticResource GhostButton}" FontSize="12" Padding="6,2" MinHeight="24" Margin="6,0,0,0" VerticalAlignment="Center" ToolTip="Проверить обновления на GitHub" AutomationProperties.Name="Проверить обновления на GitHub"/>
                <Border x:Name="BadgeOverall" Background="{DynamicResource SystemFillColorNeutralBackgroundBrush}" BorderBrush="{DynamicResource SystemFillColorNeutralBorderBrush}" BorderThickness="1" CornerRadius="4" Padding="8,2" Margin="12,0,0,0" VerticalAlignment="Center">
                    <StackPanel Orientation="Horizontal">
                        <Grid Width="14" Height="14" Margin="0,0,6,0" VerticalAlignment="Center">
                            <Ellipse x:Name="DotOverall" Width="14" Height="14" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                            <Path x:Name="GlyphOverall" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Grid>
                        <TextBlock x:Name="TxtOverallTitle" Text="Проверка..." FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                    </StackPanel>
                </Border>
            </StackPanel>

            <StackPanel Grid.Row="0" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnGlobalMode" Content="Весь трафик" Style="{StaticResource GhostButton}" FontSize="12" Padding="10,4" MinHeight="28" Margin="0,0,4,0" AutomationProperties.Name="Переключить режим весь трафик через VPN"/>
                <Button x:Name="BtnToggle" Content="Пауза" Style="{StaticResource GhostButton}" FontSize="12" Padding="10,4" MinHeight="28" Margin="0,0,4,0" AutomationProperties.Name="Пауза или возобновление Chroxy"/>
                <Button x:Name="BtnUpdate" Content="Обновить" Style="{StaticResource GhostButton}" FontSize="12" Padding="10,4" MinHeight="28" AutomationProperties.Name="Обновить правила и подписку"/>
                <Button Style="{StaticResource InfoHintButton}" Tag="hint:header_controls" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
            </StackPanel>

            <TextBlock x:Name="TxtOverallSub" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Работает в фоне сам — после настройки окно можно закрыть" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" TextWrapping="Wrap"/>
        </Grid>

        <!-- Баннер доступного обновления на GitHub -->
        <Border x:Name="BannerUpdate" Grid.Row="1" Visibility="Collapsed"
                Background="{DynamicResource SystemFillColorAttentionBackgroundBrush}"
                BorderBrush="{DynamicResource SystemFillColorAttentionBorderBrush}"
                BorderThickness="1" CornerRadius="8" Padding="12,8" Margin="0,0,0,10">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtUpdateInfo" Grid.Column="0" Text="" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center" TextWrapping="Wrap"/>
                <Button x:Name="BtnDownloadUpdate" Grid.Column="1" Content="Скачать" Style="{StaticResource PrimaryButton}" FontSize="12" Padding="10,4" MinHeight="28" Margin="8,0,0,0" AutomationProperties.Name="Скачать новую версию Chroxy"/>
                <Button x:Name="BtnDismissUpdate" Grid.Column="2" Content="Скрыть" Style="{StaticResource GhostButton}" FontSize="12" Padding="8,4" MinHeight="28" Margin="4,0,0,0" AutomationProperties.Name="Скрыть уведомление об обновлении"/>
            </Grid>
        </Border>

        <!-- Вкладки -->
        <TabControl x:Name="MainTabs" Grid.Row="2">
            <!-- Вкладка 1: Настройка -->
            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Horizontal">
                        <Path Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0" VerticalAlignment="Center"
                              Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"
                              StrokeThickness="1.35" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                              Data="M 1,3 H 13 M 4,1.5 V 4.5 M 1,8 H 13 M 9,6.5 V 9.5 M 1,13 H 13 M 5.5,11.5 V 14.5"/>
                        <TextBlock Text="Настройка" VerticalAlignment="Center"/>
                    </StackPanel>
                </TabItem.Header>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="0,0,4,0">
                        <!-- Карточка 1: Подписка VPN -->
                        <Border Background="{DynamicResource CardBackgroundFillColorDefaultBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8" Padding="16" Margin="0,0,0,12">
                            <StackPanel>
                                <Grid Margin="0,0,0,4">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                        <TextBlock Text="Подписка VPN" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                        <Button Style="{StaticResource InfoHintButton}" Tag="hint:subscription" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                    </StackPanel>
                                    <TextBlock Grid.Column="1" Text="Нет подписки? Оформите в BulbaVPN" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" VerticalAlignment="Center"/>
                                </Grid>
                                <Grid Margin="0,4,0,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBox x:Name="TxtSubUrl" Grid.Column="0" Tag="https://..." AutomationProperties.Name="Ссылка подписки VPN"/>
                                    <Button x:Name="BtnPasteSub" Grid.Column="1" Content="Вставить" Margin="8,0,0,0" AutomationProperties.Name="Вставить ссылку подписки из буфера"/>
                                    <Button x:Name="BtnBulbaSub" Grid.Column="2" Margin="8,0,0,0" ToolTip="Оформить или открыть подписку BulbaVPN в Telegram" AutomationProperties.Name="Оформить или открыть подписку BulbaVPN">
                                        <StackPanel Orientation="Horizontal">
                                            <Image x:Name="ImgBulbaLogo" Width="16" Height="16" Margin="0,0,6,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
                                            <TextBlock Text="BulbaVPN" VerticalAlignment="Center"/>
                                        </StackPanel>
                                    </Button>
                                </Grid>
                                <TextBlock x:Name="TxtSubUrlHint" Visibility="Collapsed" FontSize="12" Margin="0,6,0,0" TextWrapping="Wrap"/>
                            </StackPanel>
                        </Border>

                        <!-- Карточка 2: Дополнительный IKEv2 VPN -->
                        <Border Background="{DynamicResource CardBackgroundFillColorDefaultBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8" Padding="16" Margin="0,0,0,12">
                            <StackPanel>
                                <StackPanel Orientation="Horizontal">
                                    <CheckBox x:Name="ChkWorkVpn" Content="Дополнительный IKEv2 VPN" IsChecked="False" FontSize="14" FontWeight="SemiBold"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:work_vpn" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                                <StackPanel x:Name="PanelWorkFields" Margin="0,12,0,0">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="12"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0">
                                            <TextBlock Text="Логин" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBox x:Name="TxtWorkUser" Grid.Column="0" AutomationProperties.Name="Логин дополнительного VPN"/>
                                                <Button x:Name="BtnPasteWorkUser" Grid.Column="1" Content="Вставить" Margin="8,0,0,0" ToolTip="Вставить логин" AutomationProperties.Name="Вставить логин"/>
                                            </Grid>
                                        </StackPanel>
                                        <StackPanel Grid.Column="2">
                                            <TextBlock x:Name="LblWorkPass" Text="Пароль" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <PasswordBox x:Name="TxtWorkPass" Grid.Column="0" AutomationProperties.Name="Пароль дополнительного VPN"/>
                                                <TextBox x:Name="TxtWorkPassPlain" Grid.Column="0" Visibility="Collapsed" AutomationProperties.Name="Пароль дополнительного VPN (открытый текст)"/>
                                                <Button x:Name="BtnTogglePass" Grid.Column="1" Content="Показать" Margin="8,0,0,0" AutomationProperties.Name="Показать или скрыть пароль"/>
                                                <Button x:Name="BtnPasteWorkPass" Grid.Column="2" Content="Вставить" Margin="8,0,0,0" ToolTip="Вставить пароль" AutomationProperties.Name="Вставить пароль"/>
                                            </Grid>
                                        </StackPanel>
                                    </Grid>

                                    <Grid Margin="0,12,0,0">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="12"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0">
                                            <TextBlock Text="IPv4-подсеть (CIDR)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                            <TextBox x:Name="TxtWorkSubnet" Tag="10.10.0.0/16" AutomationProperties.Name="IPv4-подсеть дополнительного VPN"/>
                                        </StackPanel>
                                        <StackPanel Grid.Column="2">
                                            <TextBlock Text="Хост проверки доступности" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                            <TextBox x:Name="TxtWorkCheckHost" Tag="intranet.example.com (необязательно)" AutomationProperties.Name="Проверочный хост дополнительного VPN"/>
                                        </StackPanel>
                                    </Grid>

                                    <StackPanel Orientation="Horizontal" Margin="0,12,0,8">
                                        <CheckBox x:Name="ChkWorkAutoHost" Content="Автоподбор лучшего сервера из пула" IsChecked="False" FontSize="14"/>
                                        <Button Style="{StaticResource InfoHintButton}" Tag="hint:work_auto_host" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                    </StackPanel>
                                    <TextBlock Text="Пул серверов (через запятую)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                    <TextBox x:Name="TxtWorkPool" Tag="vpn1.example.com, vpn2.example.com" Margin="0,0,0,8" AutomationProperties.Name="Пул серверов IKEv2"/>
                                    <TextBlock x:Name="LblWorkHost" Text="Адрес сервера (домен или IP)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,0,0,4"/>
                                    <Grid Margin="0,0,0,4">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBox x:Name="TxtWorkHost" Grid.Column="0" Tag="vpn.example.com" AutomationProperties.Name="Адрес сервера дополнительного VPN"/>
                                        <Button x:Name="BtnPickWorkHost" Grid.Column="1" Content="Подобрать" Margin="8,0,0,0"/>
                                    </Grid>
                                    <TextBlock x:Name="TxtWorkHostInfo" Visibility="Collapsed" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" Margin="0,4,0,0"/>
                                </StackPanel>
                            </StackPanel>
                        </Border>

                        <!-- Карточка 3: ИИ-сервисы и общие опции -->
                        <Border Background="{DynamicResource CardBackgroundFillColorDefaultBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8" Padding="16" Margin="0,0,0,12">
                            <StackPanel>
                                <StackPanel Orientation="Horizontal">
                                    <CheckBox x:Name="ChkAiDedicated" Content="Отдельные стабильные узлы для ИИ" IsChecked="False" FontSize="14" FontWeight="SemiBold"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:ai_dedicated" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                                <StackPanel x:Name="PanelAiNode" Visibility="Collapsed" Margin="0,12,0,0">
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="Выберите узел из подписки или вставьте ссылку (vless://, trojan://, ss://, hy2://)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                        <TextBlock x:Name="TxtLoadedNodesCount" Grid.Column="1" Text="" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorSecondaryBrush}" VerticalAlignment="Center" Margin="8,0,8,0"/>
                                        <Button x:Name="BtnLoadAiNodes" Grid.Column="2" Content="Загрузить узлы"/>
                                    </Grid>

                                    <Border Background="{DynamicResource CardBackgroundFillColorSecondaryBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="4" Padding="12">
                                        <StackPanel>
                                            <Grid Margin="0,0,0,8">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="120"/>
                                                    <ColumnDefinition Width="120"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="Все ИИ" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorSecondaryBrush}" VerticalAlignment="Center"/>
                                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                                    <CheckBox x:Name="ChkAiAllAuto" Content="Автоузел" IsChecked="True" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:ai_auto" Margin="2,0,0,0" AutomationProperties.Name="Подробнее"/>
                                                </StackPanel>
                                                <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                                                    <CheckBox x:Name="ChkAiAllKs" Content="Kill-Switch" IsChecked="False" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center" ToolTip="Включить или выключить Kill-Switch для всех ИИ-сервисов"/>
                                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:ai_killswitch" Margin="2,0,0,0" AutomationProperties.Name="Подробнее"/>
                                                </StackPanel>
                                            </Grid>
                                            <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                            <StackPanel Margin="0,0,0,8">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="120"/>
                                                        <ColumnDefinition Width="120"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="Claude" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiAuto_claude" Grid.Column="1" Content="Автоузел" IsChecked="True" FontSize="12" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiKs_claude" Grid.Column="2" Content="Kill-Switch" IsChecked="False" FontSize="12" VerticalAlignment="Center" ToolTip="Блокировать Claude при падении или обходе туннеля"/>
                                                </Grid>
                                                <Grid x:Name="RowAiManual_claude" Visibility="Collapsed" Margin="0,8,0,0">
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ComboBox x:Name="CmbAiNode_claude" Grid.Row="0" Grid.Column="0" IsEditable="True" AutomationProperties.Name="Узел для Claude"/>
                                                    <Button x:Name="BtnPasteAi_claude" Grid.Row="0" Grid.Column="1" Content="Вставить" Margin="8,0,0,0"/>
                                                    <TextBlock x:Name="TxtAiSaved_claude" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Сохранённая ссылка (вставьте новую при смене)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" Visibility="Collapsed"/>
                                                </Grid>
                                            </StackPanel>
                                            <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                            <StackPanel Margin="0,0,0,8">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="120"/>
                                                        <ColumnDefinition Width="120"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="ChatGPT" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiAuto_chatgpt" Grid.Column="1" Content="Автоузел" IsChecked="True" FontSize="12" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiKs_chatgpt" Grid.Column="2" Content="Kill-Switch" IsChecked="False" FontSize="12" VerticalAlignment="Center" ToolTip="Блокировать ChatGPT при падении или обходе туннеля"/>
                                                </Grid>
                                                <Grid x:Name="RowAiManual_chatgpt" Visibility="Collapsed" Margin="0,8,0,0">
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ComboBox x:Name="CmbAiNode_chatgpt" Grid.Row="0" Grid.Column="0" IsEditable="True" AutomationProperties.Name="Узел для ChatGPT"/>
                                                    <Button x:Name="BtnPasteAi_chatgpt" Grid.Row="0" Grid.Column="1" Content="Вставить" Margin="8,0,0,0"/>
                                                    <TextBlock x:Name="TxtAiSaved_chatgpt" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Сохранённая ссылка (вставьте новую при смене)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" Visibility="Collapsed"/>
                                                </Grid>
                                            </StackPanel>
                                            <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                            <StackPanel Margin="0,0,0,8">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="120"/>
                                                        <ColumnDefinition Width="120"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="Gemini / Antigravity" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiAuto_gemini" Grid.Column="1" Content="Автоузел" IsChecked="True" FontSize="12" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiKs_gemini" Grid.Column="2" Content="Kill-Switch" IsChecked="False" FontSize="12" VerticalAlignment="Center" ToolTip="Блокировать Gemini / Antigravity при падении или обходе туннеля"/>
                                                </Grid>
                                                <Grid x:Name="RowAiManual_gemini" Visibility="Collapsed" Margin="0,8,0,0">
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ComboBox x:Name="CmbAiNode_gemini" Grid.Row="0" Grid.Column="0" IsEditable="True" AutomationProperties.Name="Узел для Gemini и Antigravity"/>
                                                    <Button x:Name="BtnPasteAi_gemini" Grid.Row="0" Grid.Column="1" Content="Вставить" Margin="8,0,0,0"/>
                                                    <TextBlock x:Name="TxtAiSaved_gemini" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Сохранённая ссылка (вставьте новую при смене)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" Visibility="Collapsed"/>
                                                </Grid>
                                            </StackPanel>
                                            <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                            <StackPanel Margin="0,0,0,8">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="120"/>
                                                        <ColumnDefinition Width="120"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="Cursor" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiAuto_cursor" Grid.Column="1" Content="Автоузел" IsChecked="True" FontSize="12" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiKs_cursor" Grid.Column="2" Content="Kill-Switch" IsChecked="False" FontSize="12" VerticalAlignment="Center" ToolTip="Блокировать Cursor при падении или обходе туннеля"/>
                                                </Grid>
                                                <Grid x:Name="RowAiManual_cursor" Visibility="Collapsed" Margin="0,8,0,0">
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ComboBox x:Name="CmbAiNode_cursor" Grid.Row="0" Grid.Column="0" IsEditable="True" AutomationProperties.Name="Узел для Cursor"/>
                                                    <Button x:Name="BtnPasteAi_cursor" Grid.Row="0" Grid.Column="1" Content="Вставить" Margin="8,0,0,0"/>
                                                    <TextBlock x:Name="TxtAiSaved_cursor" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Сохранённая ссылка (вставьте новую при смене)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" Visibility="Collapsed"/>
                                                </Grid>
                                            </StackPanel>
                                            <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                            <StackPanel>
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="120"/>
                                                        <ColumnDefinition Width="120"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="Perplexity" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiAuto_perplexity" Grid.Column="1" Content="Автоузел" IsChecked="True" FontSize="12" VerticalAlignment="Center"/>
                                                    <CheckBox x:Name="ChkAiKs_perplexity" Grid.Column="2" Content="Kill-Switch" IsChecked="False" FontSize="12" VerticalAlignment="Center" ToolTip="Блокировать Perplexity при падении или обходе туннеля"/>
                                                </Grid>
                                                <Grid x:Name="RowAiManual_perplexity" Visibility="Collapsed" Margin="0,8,0,0">
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="Auto"/>
                                                    </Grid.ColumnDefinitions>
                                                    <ComboBox x:Name="CmbAiNode_perplexity" Grid.Row="0" Grid.Column="0" IsEditable="True" AutomationProperties.Name="Узел для Perplexity"/>
                                                    <Button x:Name="BtnPasteAi_perplexity" Grid.Row="0" Grid.Column="1" Content="Вставить" Margin="8,0,0,0"/>
                                                    <TextBlock x:Name="TxtAiSaved_perplexity" Grid.Row="1" Grid.Column="0" Grid.ColumnSpan="2" Text="Сохранённая ссылка (вставьте новую при смене)" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" Margin="0,4,0,0" Visibility="Collapsed"/>
                                                </Grid>
                                            </StackPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>

                                <StackPanel Orientation="Horizontal">
                                    <CheckBox x:Name="ChkAiKillSwitch" Content="Блокировать все ИИ при падении или обходе узла (Kill-Switch)" IsChecked="False" FontSize="14" Margin="0,12,0,0"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:ai_killswitch" Margin="4,12,0,0" Visibility="{Binding Visibility, ElementName=ChkAiKillSwitch}" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                                <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                                    <CheckBox x:Name="ChkTrayIcon" Content="Показывать значок состояния в трее (возле часов)" IsChecked="True" FontSize="14"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:tray_icon" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                                <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                                    <CheckBox x:Name="ChkAdsBlock" Content="Блокировать рекламу в браузере и приложениях (ads.srs)" IsChecked="False" FontSize="14"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:ads_block" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                                <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                                    <CheckBox x:Name="ChkGlobalVpn" Content="Весь трафик через VPN (кроме локальной сети и рабочего VPN)" IsChecked="False" FontSize="14"/>
                                    <Button Style="{StaticResource InfoHintButton}" Tag="hint:global_vpn" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </StackPanel>
                            </StackPanel>
                        </Border>

                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button x:Name="BtnInstall" Grid.Column="0" Content="Установить и запустить" Style="{StaticResource PrimaryButton}" Padding="16,7"/>
                            <Button x:Name="BtnUninstall" Grid.Column="2" Content="Удалить конфигурацию" Style="{StaticResource DangerGhostButton}"/>
                        </Grid>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- Вкладка 2: Списки -->
            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Horizontal">
                        <Path Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0" VerticalAlignment="Center"
                              Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"
                              StrokeThickness="1.35" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                              Data="M 1.5,3 H 2.5 M 5,3 H 13 M 1.5,7.5 H 2.5 M 5,7.5 H 13 M 1.5,12 H 2.5 M 5,12 H 13"/>
                        <TextBlock Text="Списки" VerticalAlignment="Center"/>
                    </StackPanel>
                </TabItem.Header>
                <Border Background="{DynamicResource CardBackgroundFillColorDefaultBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8" Padding="16">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <TextBlock Grid.Row="0"
                                   Text="РФ, банки, заблокированные сайты, YouTube, Telegram, Meta, Discord, X, TikTok, Spotify и ИИ настроены автоматически. Здесь можно добавить сайты, программы (.exe) или проверить маршрут."
                                   FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" Margin="0,0,0,12"/>

                        <Grid Grid.Row="1" Margin="0,0,0,8">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="165"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBox x:Name="TxtCustomDomain" Grid.Column="0" Tag="Домен или имя программы" AutomationProperties.Name="Домен или имя программы для добавления или проверки"/>
                            <ComboBox x:Name="CmbDomainList" Grid.Column="1" SelectedIndex="0" Margin="8,0,0,0" AutomationProperties.Name="Выбор списка маршрутизации">
                                <ComboBoxItem Tag="vpn" Content="Через VPN"/>
                                <ComboBoxItem Tag="direct" Content="Напрямую"/>
                                <ComboBoxItem Tag="ai" Content="ИИ-сервисы"/>
                                <ComboBoxItem Tag="work" Content="Рабочие (VPN)"/>
                                <ComboBoxItem Tag="apps" Content="Программы (напрямую)"/>
                            </ComboBox>
                            <Button Grid.Column="2" Style="{StaticResource InfoHintButton}" Tag="hint:lists_routing" Margin="4,0,8,0" AutomationProperties.Name="Подробнее"/>
                            <Button x:Name="BtnAddDomain" Grid.Column="3" Content="Добавить" Style="{StaticResource PrimaryButton}" Margin="0,0,8,0"/>
                            <Button x:Name="BtnTestRoute" Grid.Column="4" Content="Проверить"/>
                            <Button Grid.Column="5" Style="{StaticResource InfoHintButton}" Tag="hint:route_test" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                        </Grid>

                        <Border x:Name="BannerRoute" Grid.Row="2" Visibility="Collapsed" Background="{DynamicResource SystemFillColorAttentionBackgroundBrush}" BorderBrush="{DynamicResource SystemFillColorAttentionBorderBrush}" BorderThickness="1" CornerRadius="8" Padding="12,8" Margin="0,0,0,8">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Grid Grid.Column="0" Width="16" Height="16" Margin="0,0,8,0" VerticalAlignment="Center">
                                    <Ellipse x:Name="DotRouteIcon" Width="16" Height="16" Fill="{DynamicResource SystemFillColorAttentionBrush}"/>
                                    <Path x:Name="GlyphRouteIcon" Width="10" Height="10" Stretch="Uniform" Data="M 6,2.5 L 6,3.1 M 6,5 L 6,9.5" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Grid>
                                <TextBlock x:Name="TxtRouteResult" Grid.Column="1" FontSize="12" Foreground="{DynamicResource TextFillColorPrimaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>

                        <Grid Grid.Row="3" Margin="0,0,0,12">
                            <ListBox x:Name="LstCustomDomains" FontSize="12" FontFamily="Cascadia Mono, Consolas" AutomationProperties.Name="Список пользовательских доменов и программ"/>
                            <TextBlock x:Name="TxtListsEmpty" Text="Список пуст — добавьте домен или программу выше" FontSize="12" Foreground="{DynamicResource TextFillColorTertiaryBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" IsHitTestVisible="False" Visibility="Collapsed"/>
                        </Grid>

                        <Grid Grid.Row="4">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button x:Name="BtnRemoveDomain" Grid.Column="0" Content="Удалить выбранный"/>
                            <StackPanel Grid.Column="2" Orientation="Horizontal">
                                <Button x:Name="BtnExportTemplate" Content="Шаблон коллеге" Style="{StaticResource GhostButton}" Margin="0,0,0,0" ToolTip="Сохранить настройки и списки для коллеги без ссылки подписки, паролей и личных узлов"/>
                                <Button Style="{StaticResource InfoHintButton}" Tag="hint:profile_template" Margin="2,0,4,0" AutomationProperties.Name="Подробнее"/>
                                <Button x:Name="BtnExportProfile" Content="Экспорт" Style="{StaticResource GhostButton}" Margin="0,0,4,0"/>
                                <Button x:Name="BtnImportProfile" Content="Импорт" Style="{StaticResource GhostButton}" Margin="0,0,4,0"/>
                                <Button x:Name="BtnOpenLists" Content="Открыть папку" Style="{StaticResource GhostButton}"/>
                            </StackPanel>
                        </Grid>
                    </Grid>
                </Border>
            </TabItem>

            <!-- Вкладка 3: Проверка -->
            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Horizontal">
                        <Path Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0" VerticalAlignment="Center"
                              Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"
                              StrokeThickness="1.35" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                              Data="M 7,1 L 12.5,3 V 7.2 C 12.5,10.5 10.1,12.8 7,14 C 3.9,12.8 1.5,10.5 1.5,7.2 V 3 Z M 4.7,7.6 L 6.3,9.2 L 9.5,5.8"/>
                        <TextBlock Text="Проверка" VerticalAlignment="Center"/>
                    </StackPanel>
                </TabItem.Header>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="0,0,4,0">
                        <Border Background="{DynamicResource CardBackgroundFillColorDefaultBrush}" BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8" Padding="16" Margin="0,0,0,12">
                            <StackPanel>
                                <Grid Margin="0,0,0,12">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" Orientation="Horizontal">
                                        <Button x:Name="BtnCheck" Content="Проверить всё" Style="{StaticResource PrimaryButton}"/>
                                        <Button Style="{StaticResource InfoHintButton}" Tag="hint:check_all" Margin="4,0,8,0" AutomationProperties.Name="Подробнее"/>
                                        <Button x:Name="BtnRestartAll" Content="Перезапустить"/>
                                        <Button Style="{StaticResource InfoHintButton}" Tag="hint:restart_all" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                    </StackPanel>
                                    <StackPanel Grid.Column="2" Orientation="Horizontal">
                                        <Button x:Name="BtnExportDiag" Content="Отчёт для помощи" Style="{StaticResource GhostButton}"/>
                                        <Button Style="{StaticResource InfoHintButton}" Tag="hint:diag_report" Margin="2,0,4,0" AutomationProperties.Name="Подробнее"/>
                                        <Button x:Name="BtnOpenLogs" Content="Логи" Style="{StaticResource GhostButton}"/>
                                    </StackPanel>
                                </Grid>

                                <Grid x:Name="RowVpnNodeControl" Visibility="Collapsed" Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="Активный узел" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                    <ComboBox x:Name="CmbActiveNode" Grid.Column="1" AutomationProperties.Name="Активный узел VPN"/>
                                    <Button x:Name="BtnSwitchNode" Grid.Column="2" Content="Переключить" Margin="8,0,0,0"/>
                                    <Button x:Name="BtnPingNodes" Grid.Column="3" Content="Пинг" Margin="8,0,0,0"/>
                                    <Button Grid.Column="4" Style="{StaticResource InfoHintButton}" Tag="hint:node_switch" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </Grid>

                                <Grid x:Name="RowAiNodeControl" Visibility="Collapsed" Margin="0,0,0,12">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <ComboBox x:Name="CmbAiGroup" Grid.Column="0" Width="140" Margin="0,0,8,0" AutomationProperties.Name="Группа ИИ-сервиса"/>
                                    <ComboBox x:Name="CmbActiveAiNode" Grid.Column="1" AutomationProperties.Name="Активный узел ИИ"/>
                                    <Button x:Name="BtnSwitchAiNode" Grid.Column="2" Content="Переключить" Margin="8,0,0,0"/>
                                    <Button x:Name="BtnPingAiNodes" Grid.Column="3" Content="Пинг" Margin="8,0,0,0"/>
                                    <Button x:Name="BtnPickCleanGoogleRow" Grid.Column="4" Content="Авто" Margin="8,0,0,0" ToolTip="Подобрать чистый узел подписки для выбранного ИИ"/>
                                    <Button Grid.Column="5" Style="{StaticResource InfoHintButton}" Tag="hint:ai_clean_pick" Margin="4,0,0,0" AutomationProperties.Name="Подробнее"/>
                                </Grid>

                                <Grid Margin="0,4,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk1" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk1" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Служба и узел" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk1" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk2" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk2" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Прямой канал (РФ)" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk2" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk3" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk3" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Через VPN" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk3" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk4" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk4" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Дополнительный VPN" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk4" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk5" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk5" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Внутренний сайт" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk5" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk6" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk6" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="ИИ-трафик и защита" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk6" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>
                                <Border Height="1" Background="{DynamicResource DividerStrokeColorDefaultBrush}" Margin="0,0,0,8"/>

                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="176"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Margin="0,0,8,0">
                                        <Ellipse x:Name="DotChk7" Width="16" Height="16" Fill="{DynamicResource SystemFillColorNeutralBrush}"/>
                                        <Path x:Name="GlyphChk7" Width="10" Height="10" Stretch="Uniform" Data="M 3,6 L 9,6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                    </Grid>
                                    <TextBlock Grid.Column="1" Text="Сеть и DNS" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtChk7" Grid.Column="2" Text="Ожидание..." FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" VerticalAlignment="Center"/>
                                </Grid>

                                <!-- InfoBar предупреждения ИИ -->
                                <Border x:Name="BannerAiHint" Visibility="Collapsed" Background="{DynamicResource SystemFillColorCautionBackgroundBrush}" BorderBrush="{DynamicResource SystemFillColorCautionBorderBrush}" BorderThickness="1" CornerRadius="8" Padding="12,12" Margin="0,12,0,0">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="Auto"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <Grid Grid.Column="0" Width="16" Height="16" Margin="0,2,8,0" VerticalAlignment="Top">
                                            <Ellipse Width="16" Height="16" Fill="{DynamicResource SystemFillColorCautionBrush}"/>
                                            <Path Width="10" Height="10" Stretch="Uniform" Data="M 6,2.5 L 6,6.5 M 6,9 L 6,9.6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Grid>
                                        <StackPanel Grid.Column="1">
                                            <TextBlock x:Name="TxtAiHint" FontSize="12" Foreground="{DynamicResource TextFillColorPrimaryBrush}" TextWrapping="Wrap"/>
                                            <WrapPanel Orientation="Horizontal" Margin="0,8,0,0">
                                                <Button x:Name="BtnPickCleanAllAi" Content="Подобрать для всех ИИ" Style="{StaticResource PrimaryButton}" Margin="0,0,8,4"/>
                                                <Button x:Name="BtnPickCleanGoogle" Content="Google" Margin="0,0,8,4"/>
                                                <Button x:Name="BtnPickCleanClaude" Content="Claude" Margin="0,0,8,4" Visibility="Collapsed"/>
                                                <Button x:Name="BtnPickCleanChatGpt" Content="ChatGPT" Margin="0,0,8,4" Visibility="Collapsed"/>
                                                <Button x:Name="BtnPickCleanCursor" Content="Cursor" Margin="0,0,8,4" Visibility="Collapsed"/>
                                                <Button x:Name="BtnPickCleanPerplexity" Content="Perplexity" Margin="0,0,8,4" Visibility="Collapsed"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Grid>
                                </Border>

                                <!-- InfoBar предупреждения DNS -->
                                <Border x:Name="BannerDnsHint" Visibility="Collapsed" Background="{DynamicResource SystemFillColorCautionBackgroundBrush}" BorderBrush="{DynamicResource SystemFillColorCautionBorderBrush}" BorderThickness="1" CornerRadius="8" Padding="12,12" Margin="0,12,0,0">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="Auto"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <Grid Grid.Column="0" Width="16" Height="16" Margin="0,2,8,0" VerticalAlignment="Top">
                                            <Ellipse Width="16" Height="16" Fill="{DynamicResource SystemFillColorCautionBrush}"/>
                                            <Path Width="10" Height="10" Stretch="Uniform" Data="M 6,2.5 L 6,6.5 M 6,9 L 6,9.6" Stroke="{DynamicResource SystemFillColorOnStatusBrush}" StrokeThickness="1.7" StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Grid>
                                        <StackPanel Grid.Column="1">
                                            <TextBlock x:Name="TxtDnsHint" FontSize="12" Foreground="{DynamicResource TextFillColorPrimaryBrush}" TextWrapping="Wrap"/>
                                            <Button x:Name="BtnOpenNetSettings" Content="Открыть настройки Сети" HorizontalAlignment="Left" Margin="0,8,0,0" Visibility="Collapsed" AutomationProperties.Name="Открыть настройки сети Windows"/>
                                        </StackPanel>
                                    </Grid>
                                </Border>
                            </StackPanel>
                        </Border>

                        <Expander x:Name="ExpLog" Header="Журнал операций" IsExpanded="False" FontSize="14">
                            <TextBox x:Name="TxtLog"
                                     Style="{StaticResource MultilineLogBox}"
                                     Height="120"
                                     IsReadOnly="True"
                                     VerticalScrollBarVisibility="Auto"
                                     TextWrapping="Wrap"
                                     AutomationProperties.Name="Журнал операций Chroxy"/>
                        </Expander>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>
        </TabControl>

        <!-- Общий попап подсказок ⓘ -->
        <Popup x:Name="PopupInfoHint" StaysOpen="False" AllowsTransparency="True" Placement="Bottom" VerticalOffset="6" HorizontalOffset="-8">
            <Border Background="{DynamicResource FlyoutBackgroundBrush}"
                    BorderBrush="{DynamicResource CardStrokeColorDefaultBrush}"
                    BorderThickness="1"
                    CornerRadius="8"
                    Padding="12,10"
                    Margin="8"
                    MaxWidth="290">
                <Border.Effect>
                    <DropShadowEffect BlurRadius="12" ShadowDepth="3" Opacity="0.16" Color="#FF000000"/>
                </Border.Effect>
                <StackPanel>
                    <TextBlock x:Name="TxtHintTitle" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextFillColorPrimaryBrush}" TextWrapping="Wrap"/>
                    <TextBlock x:Name="TxtHintBody" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" TextWrapping="Wrap" Margin="0,4,0,0"/>
                </StackPanel>
            </Border>
        </Popup>

        <!-- Футер -->
        <Grid Grid.Row="3" Margin="0,12,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="160"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtProgressLabel" Grid.Column="0" Text="Готово" FontSize="12" Foreground="{DynamicResource TextFillColorSecondaryBrush}" VerticalAlignment="Center"/>
            <ProgressBar x:Name="ProgressBar" Grid.Column="1" Minimum="0" Maximum="100" Value="0" Visibility="Collapsed" VerticalAlignment="Center"/>
        </Grid>
    </Grid>
</Window>
'@
$script:xamlText = $xamlText
